// The browser WebSocket for WebGL builds, used by GGSocket.cs. C# polls; nothing calls back into C#.
mergeInto(LibraryManager.library, {
  $GGSockets: { last: 0, all: {} },

  GGWebSocketOpen__deps: ["$GGSockets"],
  GGWebSocketOpen: function (urlPtr) {
    var id = ++GGSockets.last;
    var entry = { socket: null, events: [] };
    GGSockets.all[id] = entry;
    try {
      entry.socket = new WebSocket(UTF8ToString(urlPtr));
      entry.socket.onmessage = function (e) {
        entry.events.push("M" + e.data);
      };
      entry.socket.onclose = function (e) {
        entry.events.push("C" + e.code + " " + e.reason);
      };
    } catch (error) {
      entry.events.push("C1006 ");
    }
    return id;
  },

  GGWebSocketSend__deps: ["$GGSockets"],
  GGWebSocketSend: function (id, textPtr) {
    var entry = GGSockets.all[id];
    if (entry && entry.socket && entry.socket.readyState === 1) entry.socket.send(UTF8ToString(textPtr));
  },

  // The socket is forgotten: C# does not read from it again.
  GGWebSocketClose__deps: ["$GGSockets"],
  GGWebSocketClose: function (id, leaving) {
    var entry = GGSockets.all[id];
    if (!entry) return;
    delete GGSockets.all[id];
    if (!entry.socket) return;
    entry.socket.onmessage = null;
    entry.socket.onclose = null;
    if (leaving) entry.socket.close(1000, "leave");
    else entry.socket.close();
  },

  GGWebSocketNext__deps: ["$GGSockets"],
  GGWebSocketNext: function (id) {
    var entry = GGSockets.all[id];
    if (!entry || entry.events.length === 0) return 0;
    var next = entry.events.shift();
    var size = lengthBytesUTF8(next) + 1;
    var buffer = _malloc(size); // Unity frees it after reading the string
    stringToUTF8(next, buffer, size);
    return buffer;
  }
});
