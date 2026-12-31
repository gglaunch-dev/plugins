using System;

namespace GGLaunchSdk
{
    /// <summary>Every failure: a stable Code, a readable Message and a Hint that says what to do.</summary>
    public sealed class GGException : Exception
    {
        public string Code { get; }
        public string Hint { get; }
        public string Docs { get; }

        public GGException(string code, string message, string hint, string docs = null) : base(message)
        {
            Code = code;
            Hint = hint;
            Docs = docs ?? GGLaunch.Base + "/docs/errors.html#" + code;
        }

        public override string ToString()
        {
            return "GGException " + Code + ": " + Message + " Hint: " + Hint + " (" + Docs + ")";
        }
    }

    public sealed class GGPlayer
    {
        public string Id { get; internal set; }
        public string Name { get; internal set; }
        public bool Host { get; internal set; }
        /// <summary>Their connection dropped; they keep the seat for up to 30 s.</summary>
        public bool Away { get; internal set; }
        /// <summary>Only on your own player: the id your leaderboard entry shows.</summary>
        public string Ref { get; internal set; }
    }

    public sealed class GGDevKey
    {
        public string ProjectId { get; internal set; }
        public string PublicKey { get; internal set; }
        /// <summary>For your server or terminal only. Never put it in a game, a build or a repository.</summary>
        public string SecretKey { get; internal set; }
        public string ClaimUrl { get; internal set; }
        public string ExpiresAt { get; internal set; }
    }

    public sealed class GGRoom
    {
        public string Code { get; internal set; }
        public string InviteUrl { get; internal set; }
    }

    public sealed class GGScoreResult
    {
        public string Board { get; internal set; }
        public string Order { get; internal set; }
        /// <summary>null when the board is full and the score did not make it.</summary>
        public long? Rank { get; internal set; }
        public long? Best { get; internal set; }
        public bool Improved { get; internal set; }
    }

    public sealed class GGEntry
    {
        /// <summary>null on Leaderboard.Me.</summary>
        public string Id { get; internal set; }
        public long Rank { get; internal set; }
        public string Name { get; internal set; }
        public long Score { get; internal set; }
        /// <summary>ISO time; null on Leaderboard.Me.</summary>
        public string At { get; internal set; }
    }

    public sealed class GGLeaderboard
    {
        public string Board { get; internal set; }
        public string Order { get; internal set; }
        public long Total { get; internal set; }
        public GGEntry[] Entries { get; internal set; }
        /// <summary>This player's place, or null when they have no score on the board.</summary>
        public GGEntry Me { get; internal set; }
    }
}
