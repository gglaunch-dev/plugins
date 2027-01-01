// Just enough JSON for the GG Launch envelope. Values are kept as raw JSON text, so game data
// passes through untouched and you decode it with the JSON library of your choice.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace GGLaunchSdk
{
    public static class GGJson
    {
        /// <summary>A string as a JSON string literal, quotes included. null becomes "null".</summary>
        public static string Quote(string value)
        {
            if (value == null) return "null";
            var result = new StringBuilder("\"");
            foreach (char c in value)
            {
                if (c == '"' || c == '\\') result.Append('\\').Append(c);
                else if (c < ' ') result.Append("\\u").Append(((int)c).ToString("x4"));
                else result.Append(c);
            }
            return result.Append('"').ToString();
        }

        /// <summary>The text of a JSON string literal, or null when the raw value is not a string.</summary>
        public static string Unquote(string raw)
        {
            if (raw == null || raw.Length < 2 || raw[0] != '"') return null;
            var result = new StringBuilder();
            for (int i = 1; i < raw.Length - 1; i++)
            {
                char c = raw[i];
                if (c != '\\')
                {
                    result.Append(c);
                    continue;
                }
                char e = raw[++i];
                if (e == 'n') result.Append('\n');
                else if (e == 't') result.Append('\t');
                else if (e == 'r') result.Append('\r');
                else if (e == 'b') result.Append('\b');
                else if (e == 'f') result.Append('\f');
                else if (e == 'u')
                {
                    result.Append((char)int.Parse(raw.Substring(i + 1, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture));
                    i += 4;
                }
                else result.Append(e); // quote, backslash and slash stand for themselves
            }
            return result.ToString();
        }

        /// <summary>Member name to raw value of a JSON object. Throws FormatException on anything else.</summary>
        internal static Dictionary<string, string> ReadObject(string json)
        {
            var members = new Dictionary<string, string>();
            int i = 0;
            Expect(json, ref i, '{');
            if (Peek(json, ref i) == '}') return members;
            while (true)
            {
                string name = Unquote(ReadValue(json, ref i));
                if (name == null) throw new FormatException("Bad JSON object");
                Expect(json, ref i, ':');
                members[name] = ReadValue(json, ref i);
                if (Peek(json, ref i) == '}') return members;
                Expect(json, ref i, ',');
            }
        }

        /// <summary>The raw elements of a JSON array.</summary>
        internal static List<string> ReadArray(string json)
        {
            var items = new List<string>();
            int i = 0;
            Expect(json, ref i, '[');
            if (Peek(json, ref i) == ']') return items;
            while (true)
            {
                items.Add(ReadValue(json, ref i));
                if (Peek(json, ref i) == ']') return items;
                Expect(json, ref i, ',');
            }
        }

        private static char Peek(string s, ref int i)
        {
            while (i < s.Length && char.IsWhiteSpace(s[i])) i++;
            if (i >= s.Length) throw new FormatException("JSON ended early");
            return s[i];
        }

        private static void Expect(string s, ref int i, char c)
        {
            if (Peek(s, ref i) != c) throw new FormatException("Unexpected character in JSON");
            i++;
        }

        // Returns the next value as written, and moves past it.
        private static string ReadValue(string s, ref int i)
        {
            char first = Peek(s, ref i);
            int start = i;
            if (first == '"') SkipString(s, ref i);
            else if (first == '{' || first == '[')
            {
                int depth = 0;
                do
                {
                    char c = Peek(s, ref i);
                    if (c == '"') SkipString(s, ref i);
                    else
                    {
                        if (c == '{' || c == '[') depth++;
                        else if (c == '}' || c == ']') depth--;
                        i++;
                    }
                }
                while (depth > 0);
            }
            else
            {
                while (i < s.Length && s[i] != ',' && s[i] != '}' && s[i] != ']' && !char.IsWhiteSpace(s[i])) i++;
                if (i == start) throw new FormatException("Missing JSON value");
            }
            return s.Substring(start, i - start);
        }

        private static void SkipString(string s, ref int i)
        {
            i++; // opening quote
            while (i < s.Length && s[i] != '"') i += s[i] == '\\' ? 2 : 1;
            if (i >= s.Length) throw new FormatException("Unterminated JSON string");
            i++; // closing quote
        }
    }

    /// <summary>A parsed JSON object with typed reads. A missing or null member reads as null, false or 0.</summary>
    internal sealed class GGObject
    {
        private readonly Dictionary<string, string> members;

        private GGObject(Dictionary<string, string> members)
        {
            this.members = members;
        }

        /// <summary>null when the text is not a JSON object.</summary>
        internal static GGObject Parse(string json)
        {
            if (string.IsNullOrEmpty(json)) return null;
            try
            {
                return new GGObject(GGJson.ReadObject(json));
            }
            catch (Exception)
            {
                return null;
            }
        }

        internal string Raw(string name)
        {
            return members.TryGetValue(name, out string raw) && raw != "null" ? raw : null;
        }

        internal string Str(string name)
        {
            return GGJson.Unquote(Raw(name));
        }

        internal bool Bool(string name)
        {
            return Raw(name) == "true";
        }

        internal long? MaybeLong(string name)
        {
            string raw = Raw(name);
            if (raw == null) return null;
            if (long.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out long whole)) return whole;
            return (long)double.Parse(raw, CultureInfo.InvariantCulture);
        }

        internal long Long(string name)
        {
            return MaybeLong(name) ?? 0;
        }

        internal GGObject Object(string name)
        {
            return Parse(Raw(name));
        }

        internal List<string> Strings(string name)
        {
            var result = new List<string>();
            string raw = Raw(name);
            if (raw == null) return result;
            foreach (string item in GGJson.ReadArray(raw)) result.Add(GGJson.Unquote(item));
            return result;
        }

        internal List<int> Numbers(string name)
        {
            var result = new List<int>();
            string raw = Raw(name);
            if (raw == null) return result;
            foreach (string item in GGJson.ReadArray(raw)) result.Add(int.Parse(item, CultureInfo.InvariantCulture));
            return result;
        }

        internal List<GGObject> Objects(string name)
        {
            var result = new List<GGObject>();
            string raw = Raw(name);
            if (raw == null) return result;
            foreach (string item in GGJson.ReadArray(raw)) result.Add(Parse(item));
            return result;
        }
    }
}
