// Every address and every JSON body or frame this package sends is written here and nowhere else,
// so test/unity-kit.test.ts can read them and check them against the service.
using System.Text;

namespace GGLaunchSdk
{
    internal static class GGWire
    {
        // HTTP and WebSocket paths.
        internal const string DevKeyPath = "/api/v1/projects/dev";
        internal const string RoomsPath = "/api/v1/rooms";
        internal const string RoomInfoPath = "/api/v1/rooms/$code?key=$key&pid=$pid";
        internal const string JoinPath = "/api/v1/rooms/$code/ws?name=$name&key=$key&pid=$pid";
        internal const string ResumeSuffix = "&resume=$token";
        internal const string ScorePath = "/api/v1/leaderboards/$board/scores";
        internal const string BoardPath = "/api/v1/leaderboards/$board?limit=$limit";
        internal const string SavePath = "/api/v1/saves/$slot";
        internal const string LoadPath = "/api/v1/saves/$slot?empty=1";

        // HTTP bodies.
        internal const string CreateRoomBody = "{\"key\":$key,\"maxPlayers\":$maxPlayers,\"lasting\":$lasting}";
        internal const string ScoreBody = "{\"score\":$score,\"name\":$name,\"order\":$order}";
        internal const string SaveBody = "{\"data\":$data}";

        // WebSocket frames, client to server.
        internal const string MsgFrame = "{\"t\":\"msg\",\"data\":$data}";
        internal const string ToFrame = "{\"t\":\"to\",\"target\":$target,\"data\":$data}";
        internal const string StateFrame = "{\"t\":\"state\",\"data\":$data}";
        internal const string ByeFrame = "{\"t\":\"bye\"}";

        /// <summary>Replaces each $word in the template with the next value. Values are never scanned again.</summary>
        internal static string Fill(string template, params string[] values)
        {
            var result = new StringBuilder();
            int used = 0;
            for (int i = 0; i < template.Length; i++)
            {
                if (template[i] != '$')
                {
                    result.Append(template[i]);
                    continue;
                }
                while (i + 1 < template.Length && char.IsLetter(template[i + 1])) i++;
                result.Append(values[used++]);
            }
            return result.ToString();
        }
    }
}
