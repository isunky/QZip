import { useCallback, useEffect, useRef, useState } from "react";
import { isMac } from "../lib/platform";
import { listen } from "@tauri-apps/api/event";
import type { AccentTheme, ThemeMode } from "@qzip/ui";
import { Header } from "../components/Header";
import { Toast } from "../components/Toast";
import { HomePage } from "../features/home/HomePage";
import { BatchExtractPage, BrowserPage, CreatePage, ExtractPage, TaskCenter, type Page } from "../features/archive/ArchivePages";
import { SettingsPage } from "../features/settings/SettingsPage";
import { useAppUpdates } from "../features/settings/useAppUpdates";
import type { ArchiveSession, TaskSnapshot } from "../contracts/archive";
import { defaultAppSettings, type AppSettings, uiScaleFactor } from "../contracts/settings";
import { archiveClient } from "../lib/archiveClient";
import { settingsClient } from "../lib/settingsClient";
import appIcon from "../../src-tauri/icons/64x64.png";
import { I18nProvider } from "../components/I18nProvider";
import { localize, resolveAppLocale } from "../lib/i18n";
import { resolveThemeMode, useAppearanceStore } from "../stores/appearance";

type AppPage = Page | "settings";
const workspacePages = ["browser", "extract", "create", "batchExtract"] as const;
type WorkspacePage = typeof workspacePages[number];

type ArchiveDestination = "browser" | "extract";
type PasswordPrompt = { archive: string; destination: ArchiveDestination; message: string };
type CommandIssue = { code: string; message: string };
const demoSession: ArchiveSession = { sessionId: "demo-session", format: "zip", compressedSize: 2_189_122, estimatedUncompressedSize: 4_383_462, entryCount: 5, encrypted: false, risks: [] };
const demoTasks: TaskSnapshot[] = [
  {
    taskId: "demo-active",
    operation: "create",
    status: "running",
    displayName: "项目资料.7z",
    output: "D:\\QZip\\项目资料.7z",
    createdAt: Date.now() - 86_000,
    updatedAt: Date.now(),
    progress: { phase: "正在压缩", percent: 68, currentEntry: "素材\\产品效果图.png", elapsedSeconds: 86 },
    warnings: [],
    retryable: false
  },
  {
    taskId: "demo-completed",
    operation: "extract",
    status: "completed",
    displayName: "设计交付.zip",
    output: "D:\\QZip\\设计交付",
    createdAt: Date.now() - 420_000,
    updatedAt: Date.now() - 305_000,
    progress: { phase: "已完成", percent: 100, elapsedSeconds: 115 },
    warnings: [],
    retryable: false
  },
  {
    taskId: "demo-failed",
    operation: "extract",
    status: "failed",
    displayName: "加密备份.7z",
    createdAt: Date.now() - 610_000,
    updatedAt: Date.now() - 606_000,
    error: { code: "WRONG_PASSWORD", message: "密码错误，请重新输入后重试。", recoverable: true },
    warnings: [],
    retryable: true
  }
];

function getSystemDark(): boolean { return window.matchMedia?.("(prefers-color-scheme: dark)").matches ?? false; }

function commandIssue(reason: unknown): CommandIssue {
  if (reason && typeof reason === "object") {
    const value = reason as { code?: unknown; message?: unknown };
    return {
      code: typeof value.code === "string" ? value.code : "UNKNOWN",
      message: typeof value.message === "string" ? value.message : String(reason)
    };
  }
  if (typeof reason === "string") {
    try {
      const parsed = JSON.parse(reason) as { code?: unknown; message?: unknown };
      if (parsed && typeof parsed === "object") {
        return {
          code: typeof parsed.code === "string" ? parsed.code : "UNKNOWN",
          message: typeof parsed.message === "string" ? parsed.message : reason
        };
      }
    } catch {
      // Plain text errors are preserved below.
    }
  }
  return { code: "UNKNOWN", message: String(reason) };
}

export function App() {
  const { mode, accent, setMode, setAccent } = useAppearanceStore();
  const [systemDark, setSystemDark] = useState(getSystemDark);
  const [toast, setToast] = useState<string | null>(null);
  const [page, setPage] = useState<AppPage>("home");
  const [retainedPages, setRetainedPages] = useState<WorkspacePage[]>([]);
  const [lastWorkspace, setLastWorkspace] = useState<WorkspacePage>("browser");
  const [archiveGeneration, setArchiveGeneration] = useState(0);
  const [createGeneration, setCreateGeneration] = useState(0);
  const [batchGeneration, setBatchGeneration] = useState(0);
  const openedOutputsRef = useRef(new Set<string>());
  const navigate = useCallback((next: AppPage) => {
    setPage(next);
    if (workspacePages.includes(next as WorkspacePage)) {
      const workspace = next as WorkspacePage;
      setRetainedPages(current => current.includes(workspace) ? current : [...current, workspace]);
      setLastWorkspace(workspace);
    }
  }, []);
  const [tasks, setTasks] = useState<TaskSnapshot[]>(() => archiveClient.isTauri ? [] : demoTasks);
  const [archive, setArchive] = useState("D:\\QZip\\示例压缩包.zip");
  const [session, setSession] = useState<ArchiveSession>(demoSession);
  const [settings, setSettings] = useState<AppSettings>(defaultAppSettings);
  const updates = useAppUpdates(settings.checkUpdatesOnStartup);
  const [createInputs, setCreateInputs] = useState<string[]>([]);
  const [createFormat, setCreateFormat] = useState<"sevenZip" | "zip" | undefined>();
  const [selectedEntries, setSelectedEntries] = useState<string[]>([]);
  const [archivePassword, setArchivePassword] = useState("");
  const [batchArchives, setBatchArchives] = useState<string[]>([]);
  const [focusedTaskId, setFocusedTaskId] = useState<string | null>(null);
  const [passwordPrompt, setPasswordPrompt] = useState<PasswordPrompt | null>(null);
  const settingsRef = useRef(settings);
  const activeSessionIdRef = useRef<string | null>(null);
  const handledNativeId = useRef<string | undefined>(undefined);
  const resolvedMode = resolveThemeMode(mode, systemDark);
  const locale = resolveAppLocale(settings.language);
  const brandName = localize(locale, "轻压", "QZip");
  const text = useCallback((zhCN: string, enUS: string) => localize(locale, zhCN, enUS), [locale]);

  const applySettings = useCallback((next: AppSettings) => {
    settingsRef.current = next;
    setSettings(next);
    setMode(next.themeMode as ThemeMode);
    setAccent(next.accentTheme as AccentTheme);
  }, [setAccent, setMode]);

  const closeActiveSession = useCallback(() => {
    const sessionId = activeSessionIdRef.current;
    activeSessionIdRef.current = null;
    if (archiveClient.isTauri && sessionId) {
      void archiveClient.close(sessionId).catch(() => undefined);
    }
  }, []);

  useEffect(() => { void settingsClient.get().then(applySettings).catch(() => setToast(text("无法加载本机设置，已使用默认值。", "Could not load local settings. Defaults are being used."))); }, [applySettings, text]);
  useEffect(() => {
    if (!window.matchMedia) return;
    const media = window.matchMedia("(prefers-color-scheme: dark)");
    const onChange = () => setSystemDark(media.matches);
    media.addEventListener("change", onChange);
    return () => media.removeEventListener("change", onChange);
  }, []);

  const prepareArchive = useCallback(async (target: string, destination: ArchiveDestination, password?: string) => {
    try {
      const next = archiveClient.isTauri ? await archiveClient.prepare(target, password) : demoSession;
      const previousSessionId = activeSessionIdRef.current;
      const nextSessionId = archiveClient.isTauri ? next.sessionId : null;
      activeSessionIdRef.current = nextSessionId;
      if (previousSessionId && previousSessionId !== nextSessionId) {
        void archiveClient.close(previousSessionId).catch(() => undefined);
      }
      setRetainedPages(current => current.filter(route => route !== "browser" && route !== "extract"));
      setArchiveGeneration(current => current + 1);
      setArchive(target);
      setSession(next);
      setArchivePassword(password ?? "");
      setPasswordPrompt(null);
      setSelectedEntries([]);
      navigate(destination);
    } catch (reason) {
      const issue = commandIssue(reason);
      if (archiveClient.isTauri && issue.code === "WRONG_PASSWORD") {
        void archiveClient.recordPerformanceMarker("archive-error-presented").catch(() => undefined);
        setPasswordPrompt({
          archive: target,
          destination,
          message: password
            ? text(`密码不正确：${issue.message}`, `Incorrect password: ${issue.message}`)
            : text("此压缩包已加密，请输入密码后重试。", "This archive is encrypted. Enter its password to continue.")
        });
      } else {
        if (archiveClient.isTauri) void archiveClient.recordPerformanceMarker("archive-error-presented").catch(() => undefined);
        setPasswordPrompt(null);
        setToast(text(`无法读取压缩包：${issue.message}`, `Could not read the archive: ${issue.message}`));
      }
    }
  }, [navigate, text]);
  useEffect(() => {
    document.documentElement.dataset.mode = resolvedMode;
    document.documentElement.dataset.accent = accent;
    document.documentElement.dataset.density = settings.listDensity;
    document.documentElement.dataset.reduceMotion = String(settings.reduceMotion);
    document.documentElement.lang = locale;
    document.title = brandName;
    if (settingsClient.isTauri) {
      void import("@tauri-apps/api/webview").then(({ getCurrentWebview }) => getCurrentWebview().setZoom(uiScaleFactor[settings.uiScale])).catch(() => undefined);
      void import("@tauri-apps/api/window").then(({ getCurrentWindow }) => getCurrentWindow().setTitle(brandName)).catch(() => undefined);
    }
  }, [accent, brandName, locale, resolvedMode, settings.listDensity, settings.reduceMotion, settings.uiScale]);
  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(null), 2800);
    return () => window.clearTimeout(timer);
  }, [toast]);
  useEffect(() => {
    if (!archiveClient.isTauri || page !== "home") return;
    let secondFrame: number | undefined;
    const firstFrame = window.requestAnimationFrame(() => {
      secondFrame = window.requestAnimationFrame(() => {
        void archiveClient.recordPerformanceMarker("home-interactive").catch(() => undefined);
      });
    });
    return () => {
      window.cancelAnimationFrame(firstFrame);
      if (secondFrame !== undefined) window.cancelAnimationFrame(secondFrame);
    };
  }, [page]);
  useEffect(() => {
    if (!archiveClient.isTauri) return;
    void archiveClient.tasks().then(setTasks).catch((reason) => setToast(String(reason)));
    let stopped = false; let unlisten: (() => void) | undefined;
    void archiveClient.onTaskEvent((event) => {
      if (stopped) return;
      setTasks((current) => [event.task, ...current.filter((task) => task.taskId !== event.task.taskId)].sort((left, right) => right.updatedAt - left.updatedAt));
      const isResync = event.eventType === "task.resync";
      if (!isResync && event.task.status === "completed") {
        setToast(event.task.operation === "create" ? text("压缩文件已生成。", "Archive created.") : text("任务已完成。", "Task completed."));
      } else if (!isResync && event.task.status === "failed") {
        setToast(event.task.operation === "create"
          ? text("压缩未完成，请在任务中心查看原因并重试。", "Compression incomplete. View details and retry in the task center.")
          : text(`任务失败：${event.task.error?.message ?? "请在任务中心查看详情"}`, `Task failed: ${event.task.error?.message ?? "View details in the task center"}`));
      }
      const currentSettings = settingsRef.current;
      if (!isResync && event.task.status === "completed" && event.task.operation === "extract"
          && event.task.output && currentSettings.openFolderAfterExtract && !openedOutputsRef.current.has(event.task.taskId)) {
        openedOutputsRef.current.add(event.task.taskId);
        void archiveClient.open(event.task.output).catch(reason => setToast(text(
          `解压已完成，但无法打开文件夹：${commandIssue(reason).message}`,
          `Extraction completed, but the folder could not be opened: ${commandIssue(reason).message}`
        )));
      }
      const terminal = event.task.status === "completed" || event.task.status === "failed";
      const shouldNotify = !isResync && terminal && currentSettings.taskNotificationsEnabled && (event.task.status === "completed" ? currentSettings.notifyOnSuccess : currentSettings.notifyOnFailure);
      if (shouldNotify) {
        void import("@tauri-apps/api/window").then(async ({ getCurrentWindow }) => {
          if (!(await getCurrentWindow().isFocused())) {
            const { sendNotification } = await import("@tauri-apps/plugin-notification");
            sendNotification({
              title: event.task.status === "completed" ? text("轻压任务已完成", "QZip task completed") : text("轻压任务失败", "QZip task failed"),
              body: event.task.status === "completed" ? text("可在任务中心查看结果。", "View the result in the task center.") : text("请在任务中心查看错误信息。", "View error details in the task center.")
            });
          }
        }).catch(() => undefined);
      }
    }).then((next) => { unlisten = next; });
    return () => { stopped = true; unlisten?.(); };
  }, [text]);
  useEffect(() => {
    if (!archiveClient.isTauri) return;
    let unlisten: (() => void) | undefined;
    const handleLaunchRequest = (request: { kind: string; paths: string[]; source: string }) => {
      const target = request.paths[0];
      if (!target) return;
      if (request.kind === "open") {
        if (request.paths.length > 1) {
          setBatchGeneration(current => current + 1);
          setBatchArchives(request.paths);
          navigate("batchExtract");
        } else void prepareArchive(target, "browser");
      } else if (request.kind === "compressSevenZip" || request.kind === "compressZip") {
        const format = request.kind === "compressZip" ? "zip" : "sevenZip";
        void archiveClient.suggestCreateOutput(request.paths, format)
          .then((output) => archiveClient.create({
            inputs: request.paths,
            output,
            format,
            profile: settingsRef.current.compressionProfile,
            encryptHeaders: false,
            testAfterCreate: settingsRef.current.testAfterCreate,
            deleteSourcesAfterSuccess: false
          }))
          .then((task) => {
            setTasks((current) => [task, ...current.filter((item) => item.taskId !== task.taskId)]);

            setFocusedTaskId(task.taskId);
            navigate("tasks");
            setToast(text("已开始执行右键压缩任务。", "Context-menu compression started."));
          })
          .catch((reason) => setToast(text(`无法启动右键压缩：${String(reason)}`, `Could not start context-menu compression: ${String(reason)}`)));
      } else if (request.kind === "moreOptions") {

        setCreateGeneration(current => current + 1);
        setCreateInputs(request.paths);
        setCreateFormat(undefined);
        navigate("create");
      } else if (request.kind === "extractHere" || request.kind === "extractNamed") {
        const named = request.kind === "extractNamed";
        void archiveClient.suggestExtractOutput(target, named)
          .then((output) => archiveClient.extract({
            archive: target,
            output,
            conflictPolicy: settingsRef.current.conflictPolicy,
            acceptRisk: false
          }))
          .then((task) => {
            setTasks((current) => [task, ...current.filter((item) => item.taskId !== task.taskId)]);

            setFocusedTaskId(task.taskId);
            navigate("tasks");
            setToast(named ? text("已开始解压到同名文件夹。", "Extraction to a same-name folder started.") : text("已开始解压到此处。", "Extraction here started."));
          })
          .catch((reason) => setToast(text(`无法启动右键解压：${String(reason)}`, `Could not start context-menu extraction: ${String(reason)}`)));
      }
    };
    let disposed = false;
    let menuUnlisten: (() => void) | undefined;
    if (isMac) void listen("qzip://menu-settings", () => { navigate("settings"); })
      .then((next) => { if (disposed) next(); else menuUnlisten = next; });
    void archiveClient.onLaunchRequest(handleLaunchRequest).then((next) => { if (disposed) next(); else unlisten = next; });
    void archiveClient.takeInitialLaunchRequest().then((request) => { if (request) handleLaunchRequest(request); }).catch(() => undefined);
    let checkingPendingRequest = false;
    const checkPendingRequest = () => {
      if (checkingPendingRequest) return;
      checkingPendingRequest = true;
      void (isMac ? archiveClient.pendingNativeLaunch().then(async (item) => {
        if (item) {
          if (disposed) return null;
          if (item.id !== handledNativeId.current) {
            handleLaunchRequest(item.request);
            handledNativeId.current = item.id;
          }
          await archiveClient.acknowledgeNativeLaunch(item.id);
        }
        return null;
      }) : archiveClient.takePendingShellRequest())
        .then((request) => { if (request) handleLaunchRequest(request); })
        .catch(() => undefined)
        .finally(() => { checkingPendingRequest = false; });
    };
    checkPendingRequest();
    const pendingRequestTimer = window.setInterval(checkPendingRequest, 750);
    return () => { disposed = true; window.clearInterval(pendingRequestTimer); unlisten?.(); menuUnlisten?.(); };
  }, [navigate, prepareArchive, text]);
  useEffect(() => {
    if (!archiveClient.isTauri) return;
    let unlisten: (() => void) | undefined;
    void import("@tauri-apps/api/webview").then(({ getCurrentWebview }) => getCurrentWebview().onDragDropEvent((event) => {
      if (event.payload.type !== "drop" || !event.payload.paths.length) return;
      void archiveClient.scan(event.payload.paths)
        .then((result) => {
          if (result.normalPaths.length) {

            setCreateGeneration(current => current + 1);
            setCreateInputs(result.paths);
            setCreateFormat(undefined);
            navigate("create");
            setToast(result.archivePaths.length
              ? text("已识别混合内容，可统一创建新的压缩包。", "Mixed content detected. You can create a new archive from it.")
              : text(`已添加 ${result.paths.length} 个对象。`, `${result.paths.length} items added.`));
          } else if (result.archivePaths.length > 1) {

            setBatchGeneration(current => current + 1); setBatchArchives(result.archivePaths);
            navigate("batchExtract");
          } else if (result.archivePaths[0]) {
            void prepareArchive(result.archivePaths[0], "browser");
          }
        })
        .catch((reason) => setToast(text(`无法识别拖入内容：${commandIssue(reason).message}`, `Could not identify dropped content: ${commandIssue(reason).message}`)));
    })).then((dispose) => { unlisten = dispose; }).catch(() => undefined);
    return () => unlisten?.();
  }, [navigate, prepareArchive, text]);

  async function openArchive() {
    try {
      const selected = archiveClient.isTauri ? await archiveClient.pickInputPaths(true) : [archive];
      if (!selected[0]) return;
      if (selected.length > 1) {

        setBatchGeneration(current => current + 1); setBatchArchives(selected);
        navigate("batchExtract");
        return;
      }
      await prepareArchive(selected[0], "browser");
    } catch (reason) { setToast(String(reason)); }
  }
  function addTask(task: TaskSnapshot) { setTasks((current) => [task, ...current.filter((item) => item.taskId !== task.taskId)]); setToast(text("任务已加入队列，可在任务中心查看进度。", "Task queued. Track its progress in the task center.")); }
  function showTask(task: TaskSnapshot) { addTask(task); setFocusedTaskId(task.taskId); navigate("tasks"); }
  function goHome() { setFocusedTaskId(null); navigate("home"); }
  function closeArchive() {
    closeActiveSession();
    setArchivePassword("");
    setRetainedPages(current => current.filter(route => route !== "browser" && route !== "extract"));
    navigate("home");
  }
  function currentPage(route: AppPage = page) {
    if (route === "settings") return <SettingsPage settings={settings} updates={updates} onBack={goHome} onChanged={applySettings} onToast={setToast} />;
    if (route === "create") return <CreatePage onBack={goHome} onCreated={addTask} onOpenTasks={() => { navigate("tasks"); }} defaultFormat={createFormat ?? settings.defaultFormat} defaultProfile={settings.compressionProfile} defaultTestAfterCreate={settings.testAfterCreate} initialInputs={createInputs} />;
    if (route === "extract") return <ExtractPage archive={archive} session={session} selectedEntries={selectedEntries} onBack={() => navigate("browser")} onBrowse={() => navigate("browser")} onCreated={(task) => { addTask(task); navigate("browser"); }} extractToNamedFolder={settings.extractToNamedFolder} avoidDuplicateRootFolder={settings.avoidDuplicateRootFolder} defaultConflictPolicy={settings.conflictPolicy} initialPassword={archivePassword} />;
    if (route === "batchExtract") return <BatchExtractPage archives={batchArchives} onBack={goHome} defaultConflictPolicy={settings.conflictPolicy} extractToNamedFolder={settings.extractToNamedFolder} avoidDuplicateRootFolder={settings.avoidDuplicateRootFolder} onStarted={(nextTasks, failures) => { if (nextTasks.length) setTasks((current) => [...nextTasks, ...current.filter((item) => !nextTasks.some((next) => next.taskId === item.taskId))]); setFocusedTaskId(nextTasks[0]?.taskId ?? null); if (!failures.length) navigate("tasks"); setToast(failures.length ? text(`已启动 ${nextTasks.length} 个任务，${failures.length} 个压缩包需要单独处理。`, `${nextTasks.length} tasks started; ${failures.length} archives need individual attention.`) : text(`已启动 ${nextTasks.length} 个解压任务。`, `${nextTasks.length} extraction tasks started.`)); }} />;
    if (route === "browser") return <BrowserPage archive={archive} session={session} onBack={goHome} onClose={closeArchive} onExtract={(entries) => { setSelectedEntries(entries ?? []); navigate("extract"); }} onCreated={addTask} />;
    if (route === "tasks") return <TaskCenter tasks={tasks} focusTaskId={focusedTaskId ?? undefined} onBack={goHome} onClear={() => { if (archiveClient.isTauri) void archiveClient.clearCompleted().then(() => setTasks((current) => current.filter((task) => !["completed", "failed", "cancelled"].includes(task.status)))).catch((reason) => setToast(text(`无法清理任务：${String(reason)}`, `Could not clear tasks: ${String(reason)}`))); else setTasks((current) => current.filter((task) => !["completed", "failed", "cancelled"].includes(task.status))); }} onCancel={(taskId) => { if (archiveClient.isTauri) void archiveClient.cancel(taskId).catch((reason) => setToast(text(`无法取消任务：${String(reason)}`, `Could not cancel task: ${String(reason)}`))); else setTasks((current) => current.map((task) => task.taskId === taskId ? { ...task, status: "cancelled", updatedAt: Date.now() } : task)); }} onRetry={(taskId, password) => { if (archiveClient.isTauri) void archiveClient.retry(taskId, password).then(showTask).catch((reason) => setToast(text(`无法重试任务：${String(reason)}`, `Could not retry task: ${String(reason)}`))); else setTasks((current) => current.map((task) => task.taskId === taskId ? { ...task, status: "queued", updatedAt: Date.now(), error: undefined } : task)); }} />;
    return <HomePage onCreate={() => { setCreateGeneration(current => current + 1); setCreateInputs([]); setCreateFormat(undefined); navigate("create"); }} onOpenArchive={() => void openArchive()} />;
  }
  const activeTaskCount = tasks.filter((task) => ["queued", "scanning", "running", "cancelling"].includes(task.status)).length;
  return <I18nProvider locale={locale}><main className="qzip-app-shell"><Header activePage={page} activeTaskCount={activeTaskCount} iconSrc={appIcon} onResume={() => navigate(lastWorkspace)} resumeLabel={retainedPages.includes(lastWorkspace) && !workspacePages.includes(page as WorkspacePage) ? (lastWorkspace === "create" ? text("继续压缩", "Resume compression") : lastWorkspace === "batchExtract" ? text("继续批量解压", "Resume batch extraction") : text("返回压缩包", "Return to archive")) : undefined} onHomeClick={goHome} onTasksClick={() => { setFocusedTaskId(null); navigate("tasks"); }} onSettingsClick={() => { navigate("settings"); }} />{retainedPages.map(route => <section key={`${route}-${route === "create" ? createGeneration : route === "batchExtract" ? batchGeneration : archiveGeneration}`} className="qzip-app-content" data-page={route} hidden={page !== route}>{currentPage(route)}</section>)}{!workspacePages.includes(page as WorkspacePage) ? <section className="qzip-app-content" data-page={page}>{currentPage()}</section> : null}{passwordPrompt ? <section className="qzip-password-prompt" role="dialog" aria-modal="true" aria-labelledby="qzip-password-prompt-title"><form onSubmit={(event) => { event.preventDefault(); const data = new FormData(event.currentTarget); const password = String(data.get("password") ?? ""); if (!password) return; void prepareArchive(passwordPrompt.archive, passwordPrompt.destination, password); }}><h2 id="qzip-password-prompt-title">{text("需要压缩包密码", "Archive password required")}</h2><p>{passwordPrompt.message}</p><input name="password" type="password" autoFocus placeholder={text("请输入密码", "Enter password")} aria-label={text("压缩包密码", "Archive password")} /><div><button type="button" onClick={() => setPasswordPrompt(null)}>{text("取消", "Cancel")}</button><button type="submit">{text("继续", "Continue")}</button></div></form></section> : null}{toast ? <Toast message={toast} onClose={() => setToast(null)} /> : null}</main></I18nProvider>;
}
