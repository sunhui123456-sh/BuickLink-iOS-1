import ipaddress
import queue
import select
import socket
import socketserver
import threading
import tkinter as tk
from tkinter import messagebox, ttk


class RelayHandler(socketserver.BaseRequestHandler):
    def handle(self):
        client = self.request
        target = self.server.target
        try:
            remote = socket.create_connection(target, timeout=8)
            remote.settimeout(None)
            self.server.log("连接建立：{}:{} -> {}:{}".format(
                self.client_address[0], self.client_address[1], target[0], target[1]
            ))
        except OSError as exc:
            self.server.log("目标连接失败 {}:{}：{}".format(target[0], target[1], exc))
            return

        try:
            sockets = [client, remote]
            while True:
                readable, _, _ = select.select(sockets, [], [], 60)
                if not readable:
                    continue
                for source in readable:
                    data = source.recv(65536)
                    if not data:
                        return
                    destination = remote if source is client else client
                    destination.sendall(data)
        except (OSError, ValueError) as exc:
            self.server.log("连接结束：{}".format(exc))
        finally:
            try:
                remote.close()
            except OSError:
                pass


class RelayServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True
    block_on_close = False

    def __init__(self, bind_address, target, log_callback):
        self.target = target
        self.log = log_callback
        super().__init__(bind_address, RelayHandler)


class BuickLinkBridgeApp:
    def __init__(self, root):
        self.root = root
        self.root.title("BuickLink Windows 网络桥")
        self.root.geometry("650x540")
        self.root.minsize(600, 500)

        self.log_queue = queue.Queue()
        self.servers = []
        self.server_threads = []

        self.listen_ip = tk.StringVar()
        self.car_ip = tk.StringVar()
        self.pair_target_port = tk.StringVar()
        self.connect_target_port = tk.StringVar()
        self.pair_listen_port = tk.StringVar(value="37001")
        self.connect_listen_port = tk.StringVar(value="37002")
        self.status = tk.StringVar(value="未启动")

        self._build_ui()
        self.root.after(150, self._drain_logs)
        self.root.protocol("WM_DELETE_WINDOW", self._on_close)

    def _build_ui(self):
        outer = ttk.Frame(self.root, padding=16)
        outer.pack(fill="both", expand=True)

        ttk.Label(outer, text="BuickLink Windows 网络桥", font=("Microsoft YaHei UI", 16, "bold")).pack(anchor="w")
        ttk.Label(
            outer,
            text="把车机热点侧的 ADB TCP 端口转发到 iPhone 能访问的笔记本地址。只转发 TCP 字节流，不解密或修改 ADB/TLS 数据。",
            wraplength=600
        ).pack(anchor="w", pady=(6, 14))

        form = ttk.Frame(outer)
        form.pack(fill="x")
        fields = [
            ("笔记本连接 iPhone 热点的 IP（监听地址）", self.listen_ip),
            ("车机连接笔记本热点后的 IP（目标地址）", self.car_ip),
            ("车机 ADB 配对端口", self.pair_target_port),
            ("车机 ADB 连接端口", self.connect_target_port),
            ("提供给 iPhone 的配对转发端口", self.pair_listen_port),
            ("提供给 iPhone 的连接转发端口", self.connect_listen_port),
        ]
        for index, (label, variable) in enumerate(fields):
            ttk.Label(form, text=label).grid(row=index, column=0, sticky="w", pady=5)
            ttk.Entry(form, textvariable=variable, width=26).grid(row=index, column=1, sticky="ew", padx=(12, 0), pady=5)
        form.columnconfigure(1, weight=1)

        actions = ttk.Frame(outer)
        actions.pack(fill="x", pady=12)
        self.start_button = ttk.Button(actions, text="启动转发", command=self.start)
        self.start_button.pack(side="left")
        self.stop_button = ttk.Button(actions, text="停止转发", command=self.stop, state="disabled")
        self.stop_button.pack(side="left", padx=8)
        ttk.Label(actions, textvariable=self.status).pack(side="right")

        ttk.Label(outer, text="运行日志").pack(anchor="w")
        self.log_box = tk.Text(outer, height=13, wrap="word", state="disabled")
        self.log_box.pack(fill="both", expand=True, pady=(6, 0))

        ttk.Label(
            outer,
            text="提示：监听地址必须填写笔记本在 iPhone 个人热点网络中的 IP；不要填 0.0.0.0。Windows 防火墙询问时，仅允许专用网络访问。",
            wraplength=600
        ).pack(anchor="w", pady=(10, 0))

    def _log(self, message):
        self.log_queue.put(message)

    def _drain_logs(self):
        try:
            while True:
                line = self.log_queue.get_nowait()
                self.log_box.configure(state="normal")
                self.log_box.insert("end", line + "\n")
                self.log_box.see("end")
                self.log_box.configure(state="disabled")
        except queue.Empty:
            pass
        self.root.after(150, self._drain_logs)

    @staticmethod
    def _ip(value, label):
        try:
            return str(ipaddress.ip_address(value.strip()))
        except ValueError:
            raise ValueError("{} 不是有效 IP 地址".format(label))

    @staticmethod
    def _port(value, label):
        try:
            port = int(value.strip())
        except ValueError:
            raise ValueError("{} 必须是数字".format(label))
        if not 1 <= port <= 65535:
            raise ValueError("{} 必须在 1–65535 之间".format(label))
        return port

    def start(self):
        if self.servers:
            return
        try:
            listen_ip = self._ip(self.listen_ip.get(), "笔记本监听 IP")
            car_ip = self._ip(self.car_ip.get(), "车机 IP")
            pair_target = self._port(self.pair_target_port.get(), "车机配对端口")
            connect_target = self._port(self.connect_target_port.get(), "车机连接端口")
            pair_listen = self._port(self.pair_listen_port.get(), "配对转发端口")
            connect_listen = self._port(self.connect_listen_port.get(), "连接转发端口")
            if pair_listen == connect_listen:
                raise ValueError("两个转发端口不能相同")
        except ValueError as exc:
            messagebox.showerror("参数错误", str(exc))
            return

        try:
            pair_server = RelayServer((listen_ip, pair_listen), (car_ip, pair_target), self._log)
            try:
                connect_server = RelayServer((listen_ip, connect_listen), (car_ip, connect_target), self._log)
            except OSError:
                pair_server.server_close()
                raise
            self.servers = [pair_server, connect_server]

            for server in self.servers:
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                self.server_threads.append(thread)

            self.status.set("转发运行中")
            self.start_button.configure(state="disabled")
            self.stop_button.configure(state="normal")
            self._log("配对转发：{}:{} -> {}:{}".format(listen_ip, pair_listen, car_ip, pair_target))
            self._log("连接转发：{}:{} -> {}:{}".format(listen_ip, connect_listen, car_ip, connect_target))
            self._log("iPhone BuickLink 手动地址填写：{}，配对端口 {}，连接端口 {}".format(
                listen_ip, pair_listen, connect_listen
            ))
        except OSError as exc:
            self._close_servers()
            messagebox.showerror("启动失败", "端口监听失败：{}".format(exc))

    def _close_servers(self):
        current = self.servers
        self.servers = []
        for server in current:
            try:
                server.shutdown()
                server.server_close()
            except OSError:
                pass
        self.server_threads = []

    def stop(self):
        self._close_servers()
        self.status.set("已停止")
        self.start_button.configure(state="normal")
        self.stop_button.configure(state="disabled")
        self._log("两个 TCP 转发端口均已停止")

    def _on_close(self):
        self.stop()
        self.root.destroy()


def main():
    root = tk.Tk()
    BuickLinkBridgeApp(root)
    root.mainloop()


if __name__ == "__main__":
    main()
