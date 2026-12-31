// Add this component to an empty GameObject, set Public Key, press Play. Run a second copy (a build, or
// another machine) and join with the code shown. Click or drag to move your square.
using System;
using System.Collections.Generic;
using GGLaunchSdk;
using UnityEngine;

public class GGLobbySample : MonoBehaviour
{
    [Serializable]
    private class Move
    {
        public float x;
        public float y;
    }

    [SerializeField] private string publicKey = ""; // pk_..., never the secret key

    private readonly Dictionary<string, Vector2> targets = new Dictionary<string, Vector2>();
    private readonly Dictionary<string, Vector2> shown = new Dictionary<string, Vector2>();
    private GGConnection room;
    private string playerName = "Player";
    private string code = "";
    private string status = "";
    private bool busy;
    private bool moved;
    private float nextSend;

    private async void Join(bool create)
    {
        busy = true;
        status = "Connecting";
        try
        {
            GGLaunch.Key = publicKey;
            if (create) code = (await GGLaunch.CreateRoom(4)).Code;
            GGConnection joined = await GGLaunch.JoinRoom(code, playerName);
            if (this == null)
            {
                joined.Leave(); // the scene was closed while joining
                return;
            }
            Enter(joined);
        }
        catch (GGException e)
        {
            status = e.Message + ". " + e.Hint;
        }
        finally
        {
            busy = false;
        }
    }

    private async void CreateKey()
    {
        busy = true;
        try
        {
            GGDevKey key = await GGLaunch.CreateDevKey();
            publicKey = key.PublicKey;
            Debug.Log("Public key (paste into Public Key on this component): " + key.PublicKey);
            Debug.Log("Open this within 7 days to keep the project: " + key.ClaimUrl);
        }
        catch (GGException e)
        {
            status = e.Message + ". " + e.Hint;
        }
        finally
        {
            busy = false;
        }
    }

    private void Enter(GGConnection joined)
    {
        room = joined;
        status = "";
        targets.Clear();
        shown.Clear();
        foreach (GGPlayer p in room.Players) targets[p.Id] = new Vector2(0.5f, 0.5f);
        moved = true;

        room.OnMessage += (data, from) =>
        {
            Move move = JsonUtility.FromJson<Move>(data);
            if (targets.ContainsKey(from)) targets[from] = new Vector2(move.x, move.y);
        };
        room.OnJoin += player =>
        {
            targets[player.Id] = new Vector2(0.5f, 0.5f);
            moved = true; // tell the newcomer where we are
        };
        room.OnLeave += (id, reason) =>
        {
            targets.Remove(id);
            shown.Remove(id);
        };
        room.OnReconnecting += () => status = "Reconnecting";
        room.OnReconnected += () =>
        {
            status = "";
            moved = true;
        };
        room.OnError += error => status = error.Message + ". " + error.Hint;
        room.OnClose += (closeCode, reason) =>
        {
            room = null;
            status = "Left the room: " + reason;
        };
    }

    private void Update()
    {
        if (room == null) return;
        foreach (KeyValuePair<string, Vector2> target in targets)
        {
            Vector2 at = shown.TryGetValue(target.Key, out Vector2 current) ? current : target.Value;
            shown[target.Key] = Vector2.Lerp(at, target.Value, 12f * Time.deltaTime);
        }
        // At most about 10 sends a second, and only after a move.
        if (moved && Time.unscaledTime >= nextSend && targets.TryGetValue(room.Me.Id, out Vector2 mine))
        {
            moved = false;
            nextSend = Time.unscaledTime + 0.1f;
            room.Send(JsonUtility.ToJson(new Move { x = mine.x, y = mine.y }));
        }
    }

    private void OnGUI()
    {
        GUILayout.BeginArea(new Rect(10, 10, 320, Screen.height - 20));
        if (room == null) Lobby();
        else
        {
            GUILayout.Label("Room " + room.Code + (room.Me.Host ? " (you are the host)" : ""));
            if (GUILayout.Button("Leave")) room.Leave();
        }
        GUILayout.Label(status);
        GUILayout.EndArea();

        if (room != null) Board();
    }

    private void Lobby()
    {
        GUI.enabled = !busy;
        if (string.IsNullOrEmpty(publicKey))
        {
            GUILayout.Label("Set Public Key on this component.");
            if (GUILayout.Button("Create a dev key")) CreateKey();
        }
        else
        {
            GUILayout.Label("Nickname");
            playerName = GUILayout.TextField(playerName, 16);
            if (GUILayout.Button("Create a room")) Join(true);
            GUILayout.Label("Room code");
            code = GUILayout.TextField(code, 4);
            if (GUILayout.Button("Join")) Join(false);
        }
        GUI.enabled = true;
    }

    // Positions travel as 0 to 1, so every screen size shows the same board.
    private void Board()
    {
        var area = new Rect(340, 10, Screen.width - 350, Screen.height - 20);
        GUI.Box(area, "");
        Event input = Event.current;
        bool pressed = input.type == EventType.MouseDown || input.type == EventType.MouseDrag;
        if (pressed && area.Contains(input.mousePosition))
        {
            targets[room.Me.Id] = new Vector2((input.mousePosition.x - area.x) / area.width, (input.mousePosition.y - area.y) / area.height);
            moved = true;
        }
        foreach (GGPlayer p in room.Players)
        {
            if (!shown.TryGetValue(p.Id, out Vector2 at)) continue;
            var box = new Rect(area.x + at.x * area.width - 40, area.y + at.y * area.height - 15, 80, 30);
            GUI.Box(box, p.Away ? p.Name + " (away)" : p.Name);
        }
    }
}
