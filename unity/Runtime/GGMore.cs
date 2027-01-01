// Quick match and shared game data.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading.Tasks;

namespace GGLaunchSdk
{
    /// <summary>One shared game data entry. Anything written with the public key comes from players: check it.</summary>
    public sealed class GGData
    {
        public string Key { get; internal set; }
        /// <summary>The JSON text. null when the key does not exist, and in ListData.</summary>
        public string DataJson { get; internal set; }
        /// <summary>0 when the key does not exist.</summary>
        public long Version { get; internal set; }
        /// <summary>Written with the secret key: players cannot change it.</summary>
        public bool Locked { get; internal set; }
        /// <summary>Set by ListData and SetData.</summary>
        public long Bytes { get; internal set; }
    }

    public sealed class GGDataList
    {
        public GGData[] Keys { get; internal set; }
        /// <summary>null on the last page.</summary>
        public string Next { get; internal set; }
    }

    public static partial class GGLaunch
    {
        /// <summary>Joins an open room with the same mode and size, or makes one. Matched says which happened.</summary>
        public static async Task<GGConnection> QuickMatch(string name = "Player", string mode = "default", int maxPlayers = 8)
        {
            string body = GGWire.Fill(GGWire.MatchBody, GGJson.Quote(NeedKey()), GGJson.Quote(mode), maxPlayers.ToString(CultureInfo.InvariantCulture));
            for (int attempt = 0; ; attempt++)
            {
                GGObject match = await Request("POST", GGWire.MatchPath, body, true);
                try
                {
                    GGConnection connection = await JoinRoom(match.Str("code"), name);
                    connection.Matched = match.Bool("matched");
                    return connection;
                }
                // The seat went or the room ended before we got there: ask once more.
                catch (GGException e) when (attempt == 0 && (e.Code == "room_full" || e.Code == "not_found" || e.Code == "connection_failed"))
                {
                }
            }
        }

        /// <summary>A missing key is not an error: Version 0 and null DataJson.</summary>
        public static async Task<GGData> GetData(string key)
        {
            NeedKey();
            try
            {
                GGObject record = await Request("GET", GGWire.Fill(GGWire.DataPath, DataSegment(key)), null, true);
                return new GGData { Key = key, DataJson = record.Raw("data"), Version = record.Long("version"), Locked = record.Bool("locked") };
            }
            catch (GGException e) when (e.Code == "not_found")
            {
                return new GGData { Key = key };
            }
        }

        /// <summary>ifVersion -1: the last write wins. 0: only create. N: only if still N, else version_conflict.</summary>
        public static async Task<GGData> SetData(string key, string dataJson, long ifVersion = -1)
        {
            NeedKey();
            string data = string.IsNullOrEmpty(dataJson) ? "null" : dataJson;
            string body = ifVersion < 0 ? GGWire.Fill(GGWire.DataBody, data) : GGWire.Fill(GGWire.DataIfBody, data, ifVersion.ToString(CultureInfo.InvariantCulture));
            GGObject written = await Request("PUT", GGWire.Fill(GGWire.DataPath, DataSegment(key)), body, true);
            return new GGData { Key = key, DataJson = data, Version = written.Long("version"), Locked = written.Bool("locked"), Bytes = written.Long("bytes") };
        }

        /// <summary>Keys without their data.</summary>
        public static async Task<GGDataList> ListData(string prefix = "", int limit = 50)
        {
            NeedKey();
            string path = GGWire.Fill(GGWire.DataListPath, Uri.EscapeDataString(prefix ?? ""), limit.ToString(CultureInfo.InvariantCulture));
            GGObject page = await Request("GET", path, null, true);
            var keys = new List<GGData>();
            foreach (GGObject row in page.Objects("keys"))
            {
                keys.Add(new GGData { Key = row.Str("key"), Version = row.Long("version"), Locked = row.Bool("locked"), Bytes = row.Long("bytes") });
            }
            return new GGDataList { Keys = keys.ToArray(), Next = page.Str("next") };
        }

        // "." and ".." would vanish from the URL path; "..." reaches the server, which refuses it.
        private static string DataSegment(string key)
        {
            return key == "." || key == ".." ? "..." : Uri.EscapeDataString(key ?? "");
        }
    }
}
