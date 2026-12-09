import { contextBridge, ipcRenderer } from "electron";
import type { HostId, MetricsPayload } from "@src/shared/hosts";

type SleepResult = {
  id: string;
  label: string;
  ok: boolean;
  error?: string;
  skipped?: boolean;
};

type DisplayMode = "off" | "on" | "auto";

type DisplayResult = {
  id: string;
  label: string;
  ok: boolean;
  mode?: DisplayMode | null;
  error?: string;
};

type ScheduleHostState = {
  id: string;
  label: string;
  kind: "linux" | "darwin";
  armed: boolean;
  detail: string;
  ok: boolean;
  error?: string;
};

type ScheduleState = {
  armed: boolean;
  hosts: ScheduleHostState[];
  updatedAt: number;
};

type HostSettingsRow = {
  id: string;
  label: string;
  kind: "linux" | "darwin";
  source: "local" | "ssh";
  enabled: boolean;
  sshHost: string;
  sshPort: number;
  sshUser: string;
  sshPassword: string;
  sshScript: string;
};

contextBridge.exposeInMainWorld("pcMonitor", {
  onMetrics: (cb: (payload: MetricsPayload) => void) => {
    const listener = (
      _event: Electron.IpcRendererEvent,
      payload: MetricsPayload,
    ) => {
      cb(payload);
    };
    ipcRenderer.on("metrics", listener);
    return () => ipcRenderer.removeListener("metrics", listener);
  },
  quit: () => ipcRenderer.send("quit-app"),
  restart: () => ipcRenderer.send("restart-app"),
  getAlwaysOnTop: (): Promise<boolean> =>
    ipcRenderer.invoke("get-always-on-top"),
  setAlwaysOnTop: (next: boolean, persist = true): Promise<boolean> =>
    ipcRenderer.invoke("set-always-on-top", next, persist),
  sleepHost: (id: HostId): Promise<SleepResult> =>
    ipcRenderer.invoke("sleep-host", id),
  getDisplayMode: (id: HostId): Promise<DisplayResult> =>
    ipcRenderer.invoke("get-display-mode", id),
  setDisplayMode: (id: HostId, mode: DisplayMode): Promise<DisplayResult> =>
    ipcRenderer.invoke("set-display-mode", id, mode),
  sleepAll: (): Promise<SleepResult[]> => ipcRenderer.invoke("sleep-all"),
  restartHost: (id: HostId): Promise<SleepResult> =>
    ipcRenderer.invoke("restart-host", id),
  restartAll: (): Promise<SleepResult[]> => ipcRenderer.invoke("restart-all"),
  getAutoSleepSchedule: (): Promise<ScheduleState> =>
    ipcRenderer.invoke("get-auto-sleep-schedule"),
  setAutoSleepSchedule: (armed: boolean): Promise<ScheduleState> =>
    ipcRenderer.invoke("set-auto-sleep-schedule", armed),
  getHostSettings: (): Promise<HostSettingsRow[]> =>
    ipcRenderer.invoke("get-host-settings"),
  saveHostSettings: (rows: HostSettingsRow[]): Promise<HostSettingsRow[]> =>
    ipcRenderer.invoke("save-host-settings", rows),
  setSettingsLayout: (open: boolean): Promise<boolean> =>
    ipcRenderer.invoke("set-settings-layout", open),
});
