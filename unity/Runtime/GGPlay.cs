// Host tools, ping and the fair-play helpers (dice, cards, turns). The server decides; this only sends and receives.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading.Tasks;

namespace GGLaunchSdk
{
    /// <summary>Dice the server rolled.</summary>
    public sealed class GGRoll
    {
        public string From { get; internal set; }
        public int Sides { get; internal set; }
        public IReadOnlyList<int> Results { get; internal set; }
        public string Tag { get; internal set; }
        public long Seq { get; internal set; }
    }

    /// <summary>What everyone knows about a deck.</summary>
    public sealed class GGDeck
    {
        public string Deck { get; internal set; }
        /// <summary>Cards not dealt yet.</summary>
        public int Left { get; internal set; }
        /// <summary>Player id to the number of cards they hold.</summary>
        public IReadOnlyDictionary<string, int> Hands { get; internal set; }
        public IReadOnlyList<string> Table { get; internal set; }
    }

    public sealed class GGTurn
    {
        /// <summary>Whose turn it is; null when turns stopped.</summary>
        public string Player { get; internal set; }
        public int N { get; internal set; }
        /// <summary>Milliseconds since 1970; null without a time limit.</summary>
        public long? EndsAt { get; internal set; }
        /// <summary>"start", "end", "timeout" or "left".</summary>
        public string Reason { get; internal set; }
    }

    public sealed partial class GGConnection
    {
        private const double PingTimeout = 5;

        /// <summary>Dice the server rolled for someone, you too.</summary>
        public event Action<GGRoll> OnRolled;
        /// <summary>Deck name and your whole hand in it. Only you get it.</summary>
        public event Action<string, IReadOnlyList<string>> OnCards;
        public event Action<GGDeck> OnDeck;
        public event Action<GGTurn> OnTurn;
        /// <summary>Quick match rooms: the host opened or closed the room to new matches.</summary>
        public event Action<bool> OnOpen;

        /// <summary>Whose turn it is, or null when turns are not running.</summary>
        public string TurnPlayer { get; private set; }
        /// <summary>True in a quick match room that takes new matches.</summary>
        public bool IsOpen { get; private set; }
        /// <summary>QuickMatch only: true when the room already existed.</summary>
        public bool Matched { get; internal set; }

        private sealed class Pending
        {
            public TaskCompletionSource<int> Done = new TaskCompletionSource<int>();
            public double SentAt;
        }

        private readonly Dictionary<long, Pending> pings = new Dictionary<long, Pending>();
        private long pingNumber;

        /// <summary>Round trip to the server in milliseconds.</summary>
        public Task<int> Ping()
        {
            if (closed || !ready || reconnecting || socket == null)
            {
                throw new GGException("closed", "Connection is closed", "Ping after JoinRoom() returns, or after OnReconnected.");
            }
            long number = ++pingNumber;
            var pending = new Pending { SentAt = Now() };
            pings[number] = pending;
            socket.Send(GGWire.Fill(GGWire.PingFrame, Text(number)));
            return pending.Done.Task;
        }

        /// <summary>Host only: removes a player.</summary>
        public void Kick(string playerId)
        {
            HostOnly("kick players", "forbidden");
            SendFrame(GGWire.Fill(GGWire.KickFrame, GGJson.Quote(playerId)));
        }

        /// <summary>Host only: removes a player and keeps them out of this room.</summary>
        public void Ban(string playerId)
        {
            HostOnly("ban players", "not_host");
            SendFrame(GGWire.Fill(GGWire.BanFrame, GGJson.Quote(playerId)));
        }

        /// <summary>Host of a quick match room only: close it to new matches or open it again.</summary>
        public void SetOpen(bool open)
        {
            HostOnly("open or close matching", "bad_message");
            SendFrame(GGWire.Fill(GGWire.OpenFrame, open ? "true" : "false"));
        }

        /// <summary>The server rolls and everyone gets OnRolled. sides 2 to 1000, count 1 to 20.</summary>
        public void Roll(int sides = 6, int count = 1, string tag = "")
        {
            SendFrame(GGWire.Fill(GGWire.RollFrame, Text(sides), Text(count), GGJson.Quote(tag ?? "")));
        }

        /// <summary>Host only. preset "standard52" or "standard54"; draw "host" or "anyone".</summary>
        public void CreateDeck(string deck, string preset = "standard52", string draw = "host")
        {
            HostOnly("create a deck", "not_host");
            SendFrame(GGWire.Fill(GGWire.DeckPresetFrame, GGJson.Quote(deck), GGJson.Quote(preset), GGJson.Quote(draw)));
        }

        /// <summary>Host only: a deck of your own cards (each 1 to 24 characters).</summary>
        public void CreateCustomDeck(string deck, IEnumerable<string> cards, string draw = "host")
        {
            HostOnly("create a deck", "not_host");
            SendFrame(GGWire.Fill(GGWire.DeckCardsFrame, GGJson.Quote(deck), List(cards), GGJson.Quote(draw)));
        }

        /// <summary>Host only. to is a player id or "table".</summary>
        public void Deal(string deck, string to, int count = 1)
        {
            HostOnly("deal cards", "not_host");
            SendFrame(GGWire.Fill(GGWire.DealFrame, GGJson.Quote(deck), GGJson.Quote(to), Text(count)));
        }

        /// <summary>Take cards yourself. The deck needs draw "anyone" (the host always may).</summary>
        public void DrawCards(string deck, int count = 1)
        {
            SendFrame(GGWire.Fill(GGWire.DrawFrame, GGJson.Quote(deck), Text(count)));
        }

        /// <summary>Moves cards you hold to the table, or to another player.</summary>
        public void PlayCards(string deck, IEnumerable<string> cards, string to = "table")
        {
            SendFrame(GGWire.Fill(GGWire.PlayFrame, GGJson.Quote(deck), List(cards), GGJson.Quote(to)));
        }

        /// <summary>Host only. collect puts every hand and the table back first.</summary>
        public void ShuffleDeck(string deck, bool collect = false)
        {
            HostOnly("shuffle", "not_host");
            SendFrame(GGWire.Fill(GGWire.ShuffleFrame, GGJson.Quote(deck), collect ? "true" : "false"));
        }

        /// <summary>Asks for your hand and the deck again.</summary>
        public void GetHand(string deck)
        {
            SendFrame(GGWire.Fill(GGWire.HandFrame, GGJson.Quote(deck)));
        }

        /// <summary>Host only. order null: everyone in join order. seconds 5 to 600 per turn, 0 for no limit.</summary>
        public void StartTurns(IEnumerable<string> order = null, int seconds = 0)
        {
            HostOnly("start turns", "not_host");
            string orderPart = order == null ? "" : GGWire.Fill(GGWire.TurnOrderPart, List(order));
            string secondsPart = seconds > 0 ? GGWire.Fill(GGWire.TurnSecondsPart, Text(seconds)) : "";
            SendFrame(GGWire.Fill(GGWire.TurnsStartFrame, orderPart, secondsPart));
        }

        /// <summary>The current player or the host.</summary>
        public void EndTurn()
        {
            SendFrame(GGWire.TurnsEndFrame);
        }

        /// <summary>Host only.</summary>
        public void StopTurns()
        {
            HostOnly("stop turns", "not_host");
            SendFrame(GGWire.TurnsStopFrame);
        }

        private void HandlePlayFrame(GGObject frame)
        {
            switch (frame.Str("t"))
            {
                case "welcome":
                    IsOpen = frame.Bool("open");
                    TurnPlayer = null; // a turn frame follows when turns are running
                    break;
                case "open":
                {
                    IsOpen = frame.Bool("open");
                    bool open = IsOpen;
                    Safe(() => OnOpen?.Invoke(open));
                    break;
                }
                case "rolled":
                {
                    var roll = new GGRoll
                    {
                        From = frame.Str("from"),
                        Sides = (int)frame.Long("sides"),
                        Results = frame.Numbers("results"),
                        Tag = frame.Str("tag"),
                        Seq = frame.Long("seq")
                    };
                    Safe(() => OnRolled?.Invoke(roll));
                    break;
                }
                case "cards":
                {
                    string deck = frame.Str("deck");
                    List<string> cards = frame.Strings("cards");
                    Safe(() => OnCards?.Invoke(deck, cards));
                    break;
                }
                case "deck":
                {
                    var hands = new Dictionary<string, int>();
                    string raw = frame.Raw("hands");
                    if (raw != null)
                    {
                        foreach (KeyValuePair<string, string> hand in GGJson.ReadObject(raw)) hands[hand.Key] = int.Parse(hand.Value, CultureInfo.InvariantCulture);
                    }
                    var state = new GGDeck { Deck = frame.Str("deck"), Left = (int)frame.Long("left"), Hands = hands, Table = frame.Strings("table") };
                    Safe(() => OnDeck?.Invoke(state));
                    break;
                }
                case "turn":
                {
                    var turn = new GGTurn { Player = frame.Str("player"), N = (int)frame.Long("n"), EndsAt = frame.MaybeLong("endsAt"), Reason = frame.Str("reason") };
                    TurnPlayer = turn.Player;
                    Safe(() => OnTurn?.Invoke(turn));
                    break;
                }
                case "pong":
                {
                    long number = frame.Long("n");
                    if (pings.TryGetValue(number, out Pending pending))
                    {
                        pings.Remove(number);
                        pending.Done.TrySetResult((int)((Now() - pending.SentAt) * 1000));
                    }
                    break;
                }
            }
        }

        private void TickPings()
        {
            if (pings.Count == 0) return;
            foreach (long number in new List<long>(pings.Keys))
            {
                if (!pings.TryGetValue(number, out Pending pending) || Now() - pending.SentAt < PingTimeout) continue;
                pings.Remove(number);
                pending.Done.TrySetException(new GGException("timeout", "Ping timed out", "The connection may be dead; call Leave() and JoinRoom() again."));
            }
        }

        private void FailPings()
        {
            var waiting = new List<Pending>(pings.Values);
            pings.Clear();
            foreach (Pending pending in waiting)
            {
                pending.Done.TrySetException(new GGException("closed", "Connection is closed", "Join again with JoinRoom()."));
            }
        }

        private void HostOnly(string what, string code)
        {
            if (Me == null || !Me.Host)
            {
                throw new GGException(code, "Host only", "Only the host may " + what + "; check connection.Me.Host first, or ask the host to do it.");
            }
        }

        private static string Text(long value)
        {
            return value.ToString(CultureInfo.InvariantCulture);
        }

        // A JSON array of strings.
        private static string List(IEnumerable<string> values)
        {
            var quoted = new List<string>();
            foreach (string value in values) quoted.Add(GGJson.Quote(value));
            return "[" + string.Join(",", quoted) + "]";
        }
    }
}
