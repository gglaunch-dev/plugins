// A hidden object that delivers every connection's events on Unity's main thread.
using System.Collections.Generic;
using UnityEngine;

namespace GGLaunchSdk
{
    internal sealed class GGRunner : MonoBehaviour
    {
        private static GGRunner instance;
        private readonly List<GGConnection> connections = new List<GGConnection>();

        internal static void Add(GGConnection connection)
        {
            if (instance == null)
            {
                var host = new GameObject("GGLaunch");
                host.hideFlags = HideFlags.HideInHierarchy;
                DontDestroyOnLoad(host);
                instance = host.AddComponent<GGRunner>();
            }
            instance.connections.Add(connection);
        }

        internal static void Remove(GGConnection connection)
        {
            if (instance != null) instance.connections.Remove(connection);
        }

        private void Update()
        {
            // A copy: handlers may join or leave rooms.
            foreach (GGConnection connection in connections.ToArray()) connection.Tick();
        }

        private void OnApplicationQuit()
        {
            foreach (GGConnection connection in connections.ToArray()) connection.Leave();
        }
    }
}
