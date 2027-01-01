// One seat in one room. All of this runs on the main thread, driven by GGRunner.
using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using UnityEngine;

namespace GGLaunchSdk
{
    public sealed partial class GGConnection
    {
        private const double JoinTimeout = 10;
        private const double AttemptTimeout = 5;
        private const double GraceSeconds = 30;
        private const int QueueCap = 50;
        private static readonly double[] Backoff = { 0.5, 1, 2, 4 };

        /// <summary>Game data (raw JSON) and the sender's player id.</summary>
        public event Action<string, string> OnMessage;
        public event Action<GGPlayer> OnJoin;
        /// <summary>Player id, and "banned" when that is why (else null).</summary>
        public event Action<string, string> OnLeave;
        /// <summary>The new host's player id.</summary>
        public event Action<string> OnHost;
        /// <summary>The shared state as raw JSON, or null.</summary>
        public event Action<string> OnState;
        public event Action<string> OnAway;
        public event Action<string> OnBack;
        public event Action OnReconnecting;
        public event Action OnReconnected;
        public event Action<GGException> OnError;
        /// <summary>The connection is over for good: close code and reason.</summary>
        public event Action<int, string> OnClose;

        public string Code { get; }
        public GGPlayer Me { get; private set; }
        public IReadOnlyList<GGPlayer> Players { get { return players; } }
        /// <summary>Latest shared state (raw JSON) set by the host, or null.</summary>
        public string State { get; private set; }
        public bool IsReconnecting { get { return reconnecting; } }
        public bool IsClosed { get { return closed; } }

        private readonly string url;
        private readonly List<GGPlayer> players = new List<GGPlayer>();
        private readonly Queue<string> queue = new Queue<string>();
        private readonly TaskCompletionSource<GGConnection> joining = new TaskCompletionSource<GGConnection>();
        private IGGSocket socket;
        private string token = "";
        private bool ready;
        private bool closed;
        private bool kicked;
        private bool reconnecting;
        private int attempt;
        private double droppedAt;
        private double nextTryAt;
        private double deadline;

        internal GGConnection(string code, string url)
        {
            Code = code;
            this.url = url;
        }

        internal Task<GGConnection> Open()
        {
            deadline = Now() + JoinTimeout;
            socket = GGSocket.Open(url);
            GGRunner.Add(this);
            return joining.Task;
        }

        /// <summary>Sends JSON to everyone else in the room (not echoed back). At most about 15 times a second.</summary>
        public void Send(string dataJson)
        {
            SendFrame(GGWire.Fill(GGWire.MsgFrame, Json(dataJson)));
        }

        public void SendTo(string playerId, string dataJson)
        {
            SendFrame(GGWire.Fill(GGWire.ToFrame, GGJson.Quote(playerId), Json(dataJson)));
        }

        /// <summary>Host only: replaces the shared state (at most 32 KB). Everyone, you too, gets OnState.</summary>
        public void SetState(string dataJson)
        {
            if (Me == null || !Me.Host)
            {
                throw new GGException("forbidden", "Host only", "Only the host may set state; check connection.Me.Host first, or ask the host to do it.");
            }
            SendFrame(GGWire.Fill(GGWire.StateFrame, Json(dataJson)));
        }

        /// <summary>Call only when the player really quits. A dropped connection reconnects by itself.</summary>
        public void Leave()
        {
            if (closed) return;
            if (socket != null)
            {
                if (ready && !reconnecting)
                {
                    socket.Send(GGWire.ByeFrame); // tells the server this is not a dropped connection
                    socket.Close();
                }
                else socket.Abort();
                socket = null;
            }
            if (!ready) joining.TrySetException(new GGException("closed", "Join was cancelled", "The game quit while joining."));
            Finish(1000, "leave");
        }

        internal void Tick()
        {
            if (closed) return;
            TickPings();
            if (socket == null)
            {
                if (reconnecting && Now() >= nextTryAt)
                {
                    deadline = Now() + AttemptTimeout;
                    socket = GGSocket.Open(url + GGWire.Fill(GGWire.ResumeSuffix, Uri.EscapeDataString(token)));
                }
                return;
            }

            IGGSocket current = socket;
            // An event handler may call Leave(): stop reading then.
            while (socket == current && current.TryReceive(out GGSocketEvent received))
            {
                if (received.Text == null)
                {
                    OnSocketClosed(received.Code, received.Reason);
                    return;
                }
                bool wasReady = ready;
                OnFrame(received.Text);
                // Just joined: give the caller of JoinRoom a frame to subscribe before anything else is delivered.
                if (!wasReady && ready) return;
            }

            if (socket != current || (ready && !reconnecting) || Now() < deadline) return;
            if (!ready)
            {
                FailJoin(new GGException("timeout", "Timed out joining the room", "The server did not answer in 10 seconds; retry JoinRoom()."));
            }
            else
            {
                Drop();
                ScheduleRetry();
            }
        }

        private void OnFrame(string text)
        {
            GGObject frame = GGObject.Parse(text);
            if (frame == null) return;
            HandlePlayFrame(frame); // before the callbacks below, so they see its values
            switch (frame.Str("t"))
            {
                case "welcome":
                    Welcome(frame.Object("you"), frame.Objects("players"), frame.Raw("state"), frame.Str("resumeToken"));
                    break;
                case "joined":
                {
                    GGPlayer joined = ReadPlayer(frame.Object("player"));
                    players.Add(joined);
                    Safe(() => OnJoin?.Invoke(joined));
                    break;
                }
                case "left":
                {
                    string id = frame.Str("id");
                    string reason = frame.Str("reason");
                    players.RemoveAll(p => p.Id == id);
                    Safe(() => OnLeave?.Invoke(id, reason));
                    break;
                }
                case "away":
                {
                    string id = frame.Str("id");
                    SetAway(id, true);
                    Safe(() => OnAway?.Invoke(id));
                    break;
                }
                case "back":
                {
                    string id = frame.Str("id");
                    SetAway(id, false);
                    Safe(() => OnBack?.Invoke(id));
                    break;
                }
                case "host":
                {
                    string id = frame.Str("id");
                    foreach (GGPlayer p in players) p.Host = p.Id == id;
                    Me.Host = Me.Id == id;
                    Safe(() => OnHost?.Invoke(id));
                    break;
                }
                case "msg":
                {
                    string data = frame.Raw("data") ?? "null";
                    string from = frame.Str("from");
                    Safe(() => OnMessage?.Invoke(data, from));
                    break;
                }
                case "state":
                    State = frame.Raw("data");
                    Safe(() => OnState?.Invoke(State));
                    break;
                case "kicked":
                    kicked = true;
                    break;
                case "error":
                {
                    var error = new GGException(
                        frame.Str("code") ?? "error",
                        frame.Str("message") ?? "Server error",
                        frame.Str("hint") ?? "See " + GGLaunch.Base + "/llms.txt.",
                        frame.Str("docs"));
                    if (ready) Safe(() => OnError?.Invoke(error));
                    else FailJoin(error);
                    break;
                }
            }
        }

        private void Welcome(GGObject you, List<GGObject> everyone, string state, string resumeToken)
        {
            Me = ReadPlayer(you);
            players.Clear();
            foreach (GGObject player in everyone) players.Add(ReadPlayer(player));
            State = state;
            token = resumeToken ?? "";
            if (!ready)
            {
                ready = true;
                joining.TrySetResult(this);
            }
            else if (reconnecting)
            {
                reconnecting = false;
                while (queue.Count > 0) socket.Send(queue.Dequeue());
                Safe(() => OnReconnected?.Invoke());
            }
        }

        private static GGPlayer ReadPlayer(GGObject player)
        {
            return new GGPlayer
            {
                Id = player.Str("id"),
                Name = player.Str("name"),
                Host = player.Bool("host"),
                Away = player.Bool("away"),
                Ref = player.Str("ref")
            };
        }

        private void SetAway(string id, bool away)
        {
            foreach (GGPlayer p in players)
            {
                if (p.Id == id) p.Away = away;
            }
        }

        private void OnSocketClosed(int code, string reason)
        {
            Drop();
            if (!ready)
            {
                FailJoin(new GGException("connection_failed", "Could not join the room (close code " + code + ")", "The room may be full, closed or have an invalid nickname. Check the code and the name, then retry."));
            }
            else if (reconnecting)
            {
                ScheduleRetry();
            }
            else if (kicked || code == 4001 || code == 1008 || (code == 1001 && reason == "room expired"))
            {
                Finish(code, reason); // kicked, rate limited or the room ended: no resume
            }
            else
            {
                reconnecting = true;
                FailPings();
                droppedAt = Now();
                attempt = 0;
                Safe(() => OnReconnecting?.Invoke());
                if (!closed) ScheduleRetry();
            }
        }

        private void ScheduleRetry()
        {
            double delay = Backoff[Math.Min(attempt, Backoff.Length - 1)];
            if (Now() - droppedAt + delay > GraceSeconds)
            {
                var error = new GGException("resume_failed", "Could not reconnect before the server released your seat", "Call JoinRoom() again to take a new seat, and check the player's network connection.");
                Safe(() => OnError?.Invoke(error));
                Finish(1006, "reconnect failed");
                return;
            }
            attempt++;
            nextTryAt = Now() + delay;
        }

        private void SendFrame(string frame)
        {
            if (closed || !ready)
            {
                throw new GGException("closed", "Connection is closed", "Join again with JoinRoom(); a closed connection cannot be reused.");
            }
            if (!reconnecting)
            {
                if (socket != null) socket.Send(frame);
                return;
            }
            // Reconnecting: keep the newest frames and send them after the resume.
            queue.Enqueue(frame);
            if (queue.Count > QueueCap) queue.Dequeue();
        }

        private void Drop()
        {
            if (socket != null) socket.Abort();
            socket = null;
        }

        private void FailJoin(GGException error)
        {
            Drop();
            closed = true;
            GGRunner.Remove(this);
            joining.TrySetException(error);
        }

        private void Finish(int code, string reason)
        {
            if (closed) return;
            closed = true;
            reconnecting = false;
            queue.Clear();
            TurnPlayer = null;
            FailPings();
            GGRunner.Remove(this);
            Safe(() => OnClose?.Invoke(code, reason));
        }

        private static string Json(string dataJson)
        {
            return string.IsNullOrEmpty(dataJson) ? "null" : dataJson;
        }

        private static double Now()
        {
            return Time.realtimeSinceStartupAsDouble;
        }

        // A handler that throws must not stop the connection.
        private static void Safe(Action action)
        {
            try
            {
                action();
            }
            catch (Exception e)
            {
                Debug.LogException(e);
            }
        }
    }
}
