// The two WebSockets: ClientWebSocket everywhere, and the browser's own (Plugins/GGWebSocket.jslib) in WebGL.
// Both only queue what happens; GGConnection reads the queue on the main thread.
#if UNITY_WEBGL && !UNITY_EDITOR
using System.Runtime.InteropServices;
#else
using System;
using System.Collections.Concurrent;
using System.IO;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
#endif

namespace GGLaunchSdk
{
    internal struct GGSocketEvent
    {
        internal string Text; // a frame, or null when the socket closed
        internal int Code;
        internal string Reason;
    }

    internal interface IGGSocket
    {
        void Send(string text);
        /// <summary>A deliberate leave: close code 1000, reason "leave".</summary>
        void Close();
        /// <summary>Gives the socket up; the server sees a dropped connection if it was still open.</summary>
        void Abort();
        bool TryReceive(out GGSocketEvent received);
    }

    internal static class GGSocket
    {
        internal static IGGSocket Open(string url)
        {
#if UNITY_WEBGL && !UNITY_EDITOR
            return new GGBrowserSocket(url);
#else
            return new GGNativeSocket(url);
#endif
        }
    }

#if UNITY_WEBGL && !UNITY_EDITOR
    internal sealed class GGBrowserSocket : IGGSocket
    {
        [DllImport("__Internal")] private static extern int GGWebSocketOpen(string url);
        [DllImport("__Internal")] private static extern void GGWebSocketSend(int id, string text);
        [DllImport("__Internal")] private static extern void GGWebSocketClose(int id, int leaving);
        [DllImport("__Internal")] private static extern string GGWebSocketNext(int id);

        private readonly int id;

        internal GGBrowserSocket(string url)
        {
            id = GGWebSocketOpen(url);
        }

        public void Send(string text)
        {
            GGWebSocketSend(id, text);
        }

        public void Close()
        {
            GGWebSocketClose(id, 1);
        }

        public void Abort()
        {
            GGWebSocketClose(id, 0);
        }

        // The bridge answers null (nothing), "M" + frame, or "C" + close code + " " + reason.
        public bool TryReceive(out GGSocketEvent received)
        {
            received = new GGSocketEvent();
            string next = GGWebSocketNext(id);
            if (string.IsNullOrEmpty(next)) return false;
            if (next[0] == 'M')
            {
                received.Text = next.Substring(1);
                return true;
            }
            int space = next.IndexOf(' ');
            received.Code = int.Parse(next.Substring(1, space - 1));
            received.Reason = next.Substring(space + 1);
            return true;
        }
    }
#else
    internal sealed class GGNativeSocket : IGGSocket
    {
        private readonly ClientWebSocket socket = new ClientWebSocket();
        private readonly CancellationTokenSource cancel = new CancellationTokenSource();
        private readonly ConcurrentQueue<GGSocketEvent> events = new ConcurrentQueue<GGSocketEvent>();
        private Task sending; // ClientWebSocket allows one send at a time, so sends form a chain

        internal GGNativeSocket(string url)
        {
            Task opened = Connect(url);
            sending = opened;
            _ = Receive(opened);
        }

        private async Task Connect(string url)
        {
            await socket.ConnectAsync(new Uri(url), cancel.Token).ConfigureAwait(false);
        }

        private async Task Receive(Task opened)
        {
            try
            {
                await opened.ConfigureAwait(false);
                var buffer = new byte[16 * 1024];
                var message = new MemoryStream();
                while (true)
                {
                    WebSocketReceiveResult result = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), cancel.Token).ConfigureAwait(false);
                    if (result.MessageType == WebSocketMessageType.Close)
                    {
                        WebSocketCloseStatus status = result.CloseStatus ?? WebSocketCloseStatus.Empty;
                        events.Enqueue(new GGSocketEvent { Code = (int)status, Reason = result.CloseStatusDescription ?? "" });
                        if (socket.State == WebSocketState.CloseReceived)
                        {
                            await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "", cancel.Token).ConfigureAwait(false);
                        }
                        return;
                    }
                    message.Write(buffer, 0, result.Count);
                    if (!result.EndOfMessage) continue;
                    events.Enqueue(new GGSocketEvent { Text = Encoding.UTF8.GetString(message.ToArray()) });
                    message.SetLength(0);
                }
            }
            catch (Exception)
            {
                events.Enqueue(new GGSocketEvent { Code = 1006, Reason = "" });
            }
        }

        public void Send(string text)
        {
            var bytes = new ArraySegment<byte>(Encoding.UTF8.GetBytes(text));
            Chain(() => socket.SendAsync(bytes, WebSocketMessageType.Text, true, cancel.Token));
        }

        public void Close()
        {
            cancel.CancelAfter(3000); // do not wait for ever for the server's answer
            Chain(() => socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "leave", cancel.Token));
        }

        public void Abort()
        {
            cancel.Cancel();
            socket.Abort();
        }

        public bool TryReceive(out GGSocketEvent received)
        {
            return events.TryDequeue(out received);
        }

        private void Chain(Func<Task> next)
        {
            sending = sending.ContinueWith(previous => next(), TaskScheduler.Default).Unwrap();
        }
    }
#endif
}
