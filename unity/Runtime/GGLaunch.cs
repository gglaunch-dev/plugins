// GG Launch for Unity: rooms, leaderboards and cloud saves. Docs: https://api.gglaunch.dev/llms-full.txt
// Call everything from Unity's main thread; results and events arrive there too.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Threading.Tasks;
using UnityEngine;
using UnityEngine.Networking;

namespace GGLaunchSdk
{
    public static partial class GGLaunch
    {
        public const string DefaultBaseUrl = "https://api.gglaunch.dev";
        private const string PidPref = "gg_launch_pid";

        /// <summary>Your public key (pk_...). Never the secret key.</summary>
        public static string Key { get; set; }

        /// <summary>Change only to use another server, such as a local one.</summary>
        public static string BaseUrl { get; set; } = DefaultBaseUrl;

        internal static string Base
        {
            get { return (string.IsNullOrEmpty(BaseUrl) ? DefaultBaseUrl : BaseUrl).TrimEnd('/'); }
        }

        /// <summary>No signup: a new dev project (7 days unless claimed). Call once and keep PublicKey.</summary>
        public static async Task<GGDevKey> CreateDevKey()
        {
            GGObject devKey = await Request("POST", GGWire.DevKeyPath, null, false);
            return new GGDevKey
            {
                ProjectId = devKey.Str("projectId"),
                PublicKey = devKey.Str("publicKey"),
                SecretKey = devKey.Str("secretKey"),
                ClaimUrl = devKey.Str("claimUrl"),
                ExpiresAt = devKey.Str("expiresAt")
            };
        }

        /// <summary>maxPlayers 2 to 8, capped by your plan. A lasting room keeps its code and state when empty.</summary>
        public static async Task<GGRoom> CreateRoom(int maxPlayers = 8, bool lasting = false)
        {
            string body = GGWire.Fill(GGWire.CreateRoomBody, GGJson.Quote(NeedKey()), maxPlayers.ToString(CultureInfo.InvariantCulture), lasting ? "true" : "false");
            GGObject room = await Request("POST", GGWire.RoomsPath, body, true);
            return new GGRoom { Code = room.Str("code"), InviteUrl = room.Str("inviteUrl") };
        }

        /// <summary>Joins with a nickname (1 to 16 characters). Subscribe to events as soon as this returns.</summary>
        public static async Task<GGConnection> JoinRoom(string code, string name)
        {
            string key = Uri.EscapeDataString(NeedKey());
            string pid = Uri.EscapeDataString(PlayerId());
            string wanted = (code ?? "").Trim().ToUpperInvariant();
            string path = Uri.EscapeDataString(wanted);

            // Looking the room up first gets not_found, room_full and plan_limit back with their hints.
            GGObject info = await Request("GET", GGWire.Fill(GGWire.RoomInfoPath, path, key, pid), null, false);
            if (!info.Bool("open"))
            {
                string full = "Room is full (max " + info.Long("maxPlayers") + ")";
                throw new GGException("room_full", full, full + ". Create a new room with CreateRoom(), or one with a higher maxPlayers (2-8).");
            }

            string socketBase = "ws" + Base.Substring("http".Length);
            string url = socketBase + GGWire.Fill(GGWire.JoinPath, path, Uri.EscapeDataString(name ?? ""), key, pid);
            var connection = new GGConnection(wanted, url);
            return await connection.Open();
        }

        /// <summary>order "desc" (higher is better) or "asc" (times); fixed by the board's first score.</summary>
        public static async Task<GGScoreResult> SubmitScore(string board, long score, string name, string order = "desc")
        {
            NeedKey();
            string body = GGWire.Fill(GGWire.ScoreBody, score.ToString(CultureInfo.InvariantCulture), GGJson.Quote(name), GGJson.Quote(order));
            GGObject result = await Request("POST", GGWire.Fill(GGWire.ScorePath, Uri.EscapeDataString(board)), body, true);
            return new GGScoreResult
            {
                Board = result.Str("board"),
                Order = result.Str("order"),
                Rank = result.MaybeLong("rank"),
                Best = result.MaybeLong("best"),
                Improved = result.Bool("improved")
            };
        }

        public static async Task<GGLeaderboard> GetLeaderboard(string board, int limit = 10)
        {
            NeedKey();
            string path = GGWire.Fill(GGWire.BoardPath, Uri.EscapeDataString(board), limit.ToString(CultureInfo.InvariantCulture));
            GGObject top = await Request("GET", path, null, true);
            var entries = new List<GGEntry>();
            foreach (GGObject entry in top.Objects("entries"))
            {
                entries.Add(new GGEntry
                {
                    Id = entry.Str("id"),
                    Rank = entry.Long("rank"),
                    Name = entry.Str("name"),
                    Score = entry.Long("score"),
                    At = entry.Str("at")
                });
            }
            GGObject mine = top.Object("me");
            return new GGLeaderboard
            {
                Board = top.Str("board"),
                Order = top.Str("order"),
                Total = top.Long("total"),
                Entries = entries.ToArray(),
                Me = mine == null ? null : new GGEntry { Rank = mine.Long("rank"), Name = mine.Str("name"), Score = mine.Long("score") }
            };
        }

        /// <summary>dataJson is any JSON, for example JsonUtility.ToJson(mySave).</summary>
        public static async Task Save(string slot, string dataJson)
        {
            NeedKey();
            string body = GGWire.Fill(GGWire.SaveBody, string.IsNullOrEmpty(dataJson) ? "null" : dataJson);
            await Request("PUT", GGWire.Fill(GGWire.SavePath, Uri.EscapeDataString(slot)), body, true);
        }

        /// <summary>The saved JSON, or null when the slot is empty.</summary>
        public static async Task<string> Load(string slot)
        {
            NeedKey();
            GGObject saved = await Request("GET", GGWire.Fill(GGWire.LoadPath, Uri.EscapeDataString(slot)), null, true);
            return saved == null ? null : saved.Raw("data");
        }

        private static string NeedKey()
        {
            if (string.IsNullOrEmpty(Key))
            {
                throw new GGException("missing_key", "API key required", "Set GGLaunch.Key to your public key (pk_...); get a free dev key with GGLaunch.CreateDevKey().");
            }
            return Key;
        }

        // The anonymous player id: counts monthly players and owns this player's scores and saves. Keep it private.
        private static string PlayerId()
        {
            string saved = PlayerPrefs.GetString(PidPref, "");
            if (saved.Length >= 8 && saved.Length <= 64) return saved;
            string fresh = Guid.NewGuid().ToString("N");
            PlayerPrefs.SetString(PidPref, fresh);
            PlayerPrefs.Save();
            return fresh;
        }

        // Returns the response object, or null for 204. Every failure is a GGException.
        private static async Task<GGObject> Request(string method, string path, string body, bool asPlayer)
        {
            using (var request = new UnityWebRequest(Base + path, method))
            {
                request.downloadHandler = new DownloadHandlerBuffer();
                request.timeout = 10;
                if (body != null)
                {
                    request.uploadHandler = new UploadHandlerRaw(Encoding.UTF8.GetBytes(body));
                    request.SetRequestHeader("Content-Type", "application/json");
                }
                if (!string.IsNullOrEmpty(Key)) request.SetRequestHeader("X-GG-Key", Key);
                if (asPlayer) request.SetRequestHeader("X-GG-Player", PlayerId());

                var done = new TaskCompletionSource<bool>();
                request.SendWebRequest().completed += operation => done.TrySetResult(true);
                await done.Task;

                long status = request.responseCode;
                if (request.result == UnityWebRequest.Result.ConnectionError || status == 0)
                {
                    throw new GGException("network", "Could not reach the server", "Check your connection and that GGLaunch.BaseUrl points at the GG Launch server, then retry.");
                }
                if (status == 204) return null;
                GGObject reply = GGObject.Parse(request.downloadHandler.text);
                if (status >= 200 && status < 300 && reply != null) return reply;

                GGObject error = reply == null ? null : reply.Object("error");
                string code = error == null ? null : error.Str("code");
                string message = error == null ? null : error.Str("message");
                string hint = error == null ? null : error.Str("hint");
                string docs = error == null ? null : error.Str("docs");
                throw new GGException(
                    code ?? "http_" + status,
                    message ?? "Request failed (" + status + ")",
                    hint ?? "Check the request against " + Base + "/llms.txt.",
                    docs);
            }
        }
    }
}
