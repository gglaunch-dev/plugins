/** GG Launch JS SDK. Zero dependencies; works in browsers and Node 22+. */
export declare class GGError extends Error {
    readonly code: string;
    readonly hint: string;
    readonly docs: string;
    constructor(code: string, message: string, hint: string, docs?: string);
}
/** `ref` is only on your own player (`conn.me`): the id your leaderboard entry shows, used for bans. */
export type Player = {
    id: string;
    name: string;
    host: boolean;
    away?: boolean;
    ref?: string;
};
export type CreatedRoom = {
    code: string;
    inviteUrl: string;
};
export type ClientOptions = {
    key?: string;
    baseUrl?: string;
    /** false: no automatic error reports from this page (`client.reportError` still sends). */
    errors?: boolean;
};
export type DevKey = {
    projectId: string;
    publicKey: string;
    secretKey: string;
    claimUrl: string;
    expiresAt: string;
    limits: {
        maxPlayersPerRoom: number;
        ccu: number;
        mau: number;
        roomsPerDay: number;
        relayHoursPerMonth: number;
        leaderboards: number;
        dataKeys: number;
        lastingRooms: number;
        lastingRoomDays: number;
    };
};
export type Roll = {
    from: string;
    sides: number;
    results: number[];
    tag?: string;
    seq: number;
};
/** What everyone knows about a deck: cards left to deal, cards per player and the table. */
export type DeckState = {
    deck: string;
    left: number;
    hands: Record<string, number>;
    table: string[];
};
/** `player` is null when turns have stopped. `endsAt` (ms) only with a time limit. */
export type Turn = {
    player: string | null;
    n: number;
    endsAt?: number;
    reason: "start" | "end" | "timeout" | "left";
};
export type DeckOptions = {
    cards?: string[];
    preset?: "standard52" | "standard54";
    draw?: "host" | "anyone";
};
export type Events = {
    message: (data: unknown, fromId: string) => void;
    join: (player: Player) => void;
    /** reason is "banned" when the host or the owner banned them. */
    leave: (id: string, reason?: "banned") => void;
    host: (id: string) => void;
    state: (data: unknown) => void;
    error: (error: GGError) => void;
    close: (code: number, reason: string) => void;
    away: (id: string) => void;
    back: (id: string) => void;
    reconnecting: () => void;
    reconnected: () => void;
    /** Quick match rooms: the host opened or closed the room to new matches. */
    open: (open: boolean) => void;
    /** Fast mode: how game data to this player currently travels. */
    link: (playerId: string, kind: "p2p" | "relay") => void;
    /** Dice the server rolled for someone (yours too). */
    rolled: (roll: Roll) => void;
    /** Your whole hand in a deck. Only you receive it. */
    cards: (deck: string, cards: string[]) => void;
    deck: (state: DeckState) => void;
    turn: (turn: Turn) => void;
};
export type SendOptions = {
    reliable?: boolean;
};
export type JoinOptions = {
    name: string;
    fast?: boolean;
    privacy?: "direct" | "relay";
};
export type MatchOptions = Partial<JoinOptions> & {
    mode?: string;
    maxPlayers?: number;
};
export type Connection = {
    /** quickMatch only: true when it put you in a room that already existed. */
    readonly matched: boolean;
    /** The room code, to show or to build an invite link (`?room=CODE`). */
    readonly code: string;
    /** Address of an SVG QR code of the room's invite link, to show in an <img>. */
    readonly qrUrl: string;
    readonly me: Player;
    readonly players: Player[];
    readonly state: unknown;
    /** Quick match rooms: whether the room takes new matches. undefined in private rooms. */
    readonly open: boolean | undefined;
    send(data: unknown, opts?: SendOptions): void;
    sendTo(playerId: string, data: unknown, opts?: SendOptions): void;
    setState(data: unknown): void;
    kick(playerId: string): void;
    /** Host only: remove a player and keep them out of this room. */
    ban(playerId: string): void;
    /** Host of a quick match room only: close it to new matches (the game started) or open it again. */
    setOpen(open: boolean): void;
    ping(): Promise<number>;
    /** The server rolls and tells everyone with a "rolled" event. */
    roll(opts?: {
        sides?: number;
        count?: number;
        tag?: string;
    }): void;
    /** Server-shuffled cards. All but draw, play and hand are host only. */
    readonly deck: {
        create(name: string, opts: DeckOptions): void;
        deal(name: string, opts: {
            to: string;
            count?: number;
        }): void;
        draw(name: string, count?: number): void;
        play(name: string, cards: string[], opts?: {
            to?: string;
        }): void;
        shuffle(name: string, opts?: {
            collect?: boolean;
        }): void;
        /** Asks for your hand and the deck again: "cards" and "deck" events. */
        hand(name: string): void;
    };
    /** Turns kept by the server. Check `current` before acting on a move. */
    readonly turns: {
        /** The player id whose turn it is, or null. */
        readonly current: string | null;
        start(opts?: {
            order?: string[];
            seconds?: number;
        }): void;
        end(): void;
        stop(): void;
    };
    leave(): void;
    on<E extends keyof Events>(event: E, handler: Events[E]): () => void;
};
export type ScoreOrder = "desc" | "asc";
export type ScoreResult = {
    board: string;
    order: ScoreOrder;
    rank: number | null;
    best: number | null;
    improved: boolean;
};
export type LeaderboardEntry = {
    id: string;
    rank: number;
    name: string;
    score: number;
    at: string;
};
export type Leaderboard = {
    board: string;
    order: ScoreOrder;
    total: number;
    entries: LeaderboardEntry[];
    me: {
        rank: number;
        name: string;
        score: number;
    } | null;
};
export type SaveResult = {
    slot: string;
    bytes: number;
    updatedAt: string;
};
export type DataRecord = {
    data: unknown;
    version: number;
    locked: boolean;
    updatedAt: string;
};
export type DataWrite = {
    key: string;
    version: number;
    bytes: number;
    locked: boolean;
    updatedAt: string;
};
export type DataList = {
    keys: {
        key: string;
        bytes: number;
        version: number;
        locked: boolean;
        updatedAt: string;
    }[];
    next: string | null;
};
export type ListOptions = {
    prefix?: string;
    limit?: number;
    after?: string;
};
export type Client = {
    /** `lasting`: the room keeps its code and state after everyone leaves. */
    createRoom(opts?: {
        maxPlayers?: number;
        lasting?: boolean;
    }): Promise<CreatedRoom>;
    joinRoom(code: string, opts: JoinOptions): Promise<Connection>;
    /** Join an open room with the same mode and size, or make one: no code to share. */
    quickMatch(opts?: MatchOptions): Promise<Connection>;
    submitScore(board: string, score: number, opts: {
        name: string;
        order?: ScoreOrder;
    }): Promise<ScoreResult>;
    getLeaderboard(board: string, opts?: {
        limit?: number;
    }): Promise<Leaderboard>;
    save(slot: string, data: unknown): Promise<SaveResult>;
    /** Resolves with the saved data, or null when the slot is empty. */
    load(slot: string): Promise<unknown>;
    /** Deletes this player's saves and leaderboard entries in this game. Cannot be undone. */
    forgetMe(): Promise<void>;
    /** Shared game data every player reads. Resolves with null when the key does not exist. */
    getData(key: string): Promise<DataRecord | null>;
    /** Untrusted and last write wins, unless ifVersion is sent (0: only create). Rejects with version_conflict or forbidden. */
    setData(key: string, data: unknown, opts?: {
        ifVersion?: number;
    }): Promise<DataWrite>;
    listData(opts?: ListOptions): Promise<DataList>;
    /** Send a caught error to the game's maker. Never throws; at most 5 reports per page load. */
    reportError(err: unknown, note?: string): void;
};
/** Minimal WebSocket surface the SDK needs. */
export type WebSocketLike = {
    readyState: number;
    send(data: string): void;
    close(code?: number, reason?: string): void;
    addEventListener(type: string, listener: (ev: never) => void): void;
};
/** Minimal RTCDataChannel / RTCPeerConnection surface used by fast mode (lets tests inject a fake). */
export type RtcChannelLike = {
    readonly label: string;
    readonly readyState: string;
    onopen: (() => void) | null;
    onclose: (() => void) | null;
    onmessage: ((ev: {
        data: unknown;
    }) => void) | null;
    send(data: string): void;
    close(): void;
};
export type RtcPeerLike = {
    readonly signalingState: string;
    readonly iceConnectionState: string;
    readonly localDescription: {
        type: string;
        sdp?: string;
    } | null;
    onnegotiationneeded: (() => void) | null;
    onicecandidate: ((ev: {
        candidate: unknown;
    }) => void) | null;
    oniceconnectionstatechange: (() => void) | null;
    ondatachannel: ((ev: {
        channel: RtcChannelLike;
    }) => void) | null;
    createDataChannel(label: string, init?: {
        ordered?: boolean;
        maxRetransmits?: number;
    }): RtcChannelLike;
    setLocalDescription(desc?: unknown): Promise<void>;
    setRemoteDescription(desc: unknown): Promise<void>;
    addIceCandidate(c: unknown): Promise<void>;
    restartIce?(): void;
    close(): void;
};
export type RtcConfig = {
    iceServers: unknown[];
    iceTransportPolicy?: "relay";
};
/** @internal Test-only injection points. Not part of the public API. */
export type InternalClientOptions = ClientOptions & {
    _fetch?: (url: string, init?: RequestInit) => Promise<Response>;
    _ws?: (url: string) => WebSocketLike;
    /** Overrides the 30 s reconnect window (ms). */
    _graceMs?: number;
    /** Overrides the reconnect backoff (ms). */
    _backoff?: number[];
    /** Replaces `new RTCPeerConnection(config)`. */
    _rtc?: (config: RtcConfig) => RtcPeerLike;
    /** Stands in for `window` as the source of error events. */
    _errorTarget?: ErrorTargetLike;
};
/** The part of `window` that error reporting listens on. */
export type ErrorTargetLike = {
    addEventListener(type: string, listener: (ev: never) => void): void;
};
/** Zero-signup start: creates a dev project (7 days, tightly capped) and returns its keys. */
export declare function createDevKey(opts?: {
    baseUrl?: string;
}): Promise<DevKey>;
export declare function createClient(options?: ClientOptions): Client;
export declare const createRoom: (opts: {
    key: string;
    maxPlayers?: number;
    lasting?: boolean;
    baseUrl?: string;
}) => Promise<CreatedRoom>;
export declare const joinRoom: (code: string, opts: JoinOptions & {
    key: string;
    baseUrl?: string;
}) => Promise<Connection>;
type Shared = {
    key: string;
    baseUrl?: string;
};
export declare const quickMatch: (opts: MatchOptions & Shared) => Promise<Connection>;
export declare const submitScore: (board: string, score: number, opts: Shared & {
    name: string;
    order?: ScoreOrder;
}) => Promise<ScoreResult>;
export declare const getLeaderboard: (board: string, opts: Shared & {
    limit?: number;
}) => Promise<Leaderboard>;
export declare const save: (slot: string, data: unknown, opts: Shared) => Promise<SaveResult>;
export declare const load: (slot: string, opts: Shared) => Promise<unknown>;
export declare const getData: (key: string, opts: Shared) => Promise<DataRecord | null>;
export declare const setData: (key: string, data: unknown, opts: Shared & {
    ifVersion?: number;
}) => Promise<DataWrite>;
export declare const listData: (opts: Shared & ListOptions) => Promise<DataList>;
export {};
