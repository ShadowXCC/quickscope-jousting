using System.Net.WebSockets;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Threading.Channels;
using Qsj.Service.Auth;

namespace Qsj.Service.Queue;

/// <summary>
/// The queue's WebSocket, /v1/queue?build=0.26.0 (M26), with the player's token as a bearer. JSON
/// text frames, snake_case, one object each, keyed by "op".
///
/// <para>The client says: join {queues}, leave {queues} (none: all), accept, decline, ping {t}.</para>
/// <para>The service says: hello, status (every 2 s), found, accepted, busy, ready, requeued, removed,
/// error, pong, closed.</para>
///
/// While it is open the service stays up: Container Apps counts an open connection as work, so a
/// replica is never scaled away from under someone waiting in the queue.
/// </summary>
public static class QueueSocket
{
    private const int MaxMessage = 4096;

    private static readonly JsonSerializerOptions Json = new() { PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower };

    public static async Task Handle(HttpContext ctx, Matchmaker matchmaker, ILoggerFactory logs)
    {
        if (!ctx.WebSockets.IsWebSocketRequest)
        {
            await Endpoints.Err(400, "websocket", "A WebSocket, please.").ExecuteAsync(ctx);
            return;
        }
        var log = logs.CreateLogger("Qsj.Queue");
        var steamId = ctx.User.FindFirstValue("sub")!;
        var persona = ctx.User.FindFirstValue("name") ?? Personas.Fallback(steamId);
        var build = ctx.Request.Query["build"].ToString();
        using var ws = await ctx.WebSockets.AcceptWebSocketAsync();
        var stop = ctx.RequestAborted;
        var client = new SocketClient(ws);
        var writer = client.WriteAsync(stop);
        try
        {
            await matchmaker.AttachAsync(steamId, persona, build, client, stop);
            var buffer = new byte[MaxMessage];
            while (ws.State == WebSocketState.Open && !client.Closing)
            {
                var text = await ReadAsync(ws, buffer, stop);
                if (text is null)
                {
                    break;
                }
                await DispatchAsync(text, steamId, matchmaker, client, stop);
            }
        }
        catch (OperationCanceledException)
        {
        }
        catch (WebSocketException e)
        {
            log.LogInformation("{SteamId}'s queue connection ended: {Why}", steamId, e.WebSocketErrorCode);
        }
        finally
        {
            matchmaker.Detach(steamId, client);
            client.Complete();
            try
            {
                await writer;
            }
            catch (Exception e) when (e is OperationCanceledException or WebSocketException)
            {
            }
        }
    }

    private static async Task DispatchAsync(string text, string steamId, Matchmaker mm, SocketClient client, CancellationToken ct)
    {
        JsonElement m;
        try
        {
            m = JsonDocument.Parse(text).RootElement;
        }
        catch (JsonException)
        {
            client.Send(new { op = "error", code = "json", message = "Not JSON." });
            return;
        }
        var op = m.ValueKind == JsonValueKind.Object && m.TryGetProperty("op", out var o) && o.ValueKind == JsonValueKind.String ? o.GetString() : "";
        switch (op)
        {
            case "join":
                await mm.JoinAsync(steamId, Names(m), ct);
                break;
            case "leave":
                mm.Leave(steamId, Names(m));
                break;
            case "accept":
                mm.Accept(steamId);
                break;
            case "decline":
                mm.Decline(steamId);
                break;
            case "ping":
                client.Send(new { op = "pong", t = m.TryGetProperty("t", out var t) && t.TryGetInt64(out var v) ? v : 0 });
                break;
            default:
                client.Send(new { op = "error", code = "op", message = "Unknown op." });
                break;
        }
    }

    private static List<string> Names(JsonElement m) =>
        m.TryGetProperty("queues", out var q) && q.ValueKind == JsonValueKind.Array
            ? q.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String).Select(x => x.GetString()!).Take(4).ToList()
            : [];

    /// <summary>One whole text message, or null when the other side closed. A message too long ends the connection.</summary>
    private static async Task<string?> ReadAsync(WebSocket ws, byte[] buffer, CancellationToken ct)
    {
        var used = 0;
        while (true)
        {
            if (used == buffer.Length)
            {
                await ws.CloseAsync(WebSocketCloseStatus.MessageTooBig, "too long", ct);
                return null;
            }
            var r = await ws.ReceiveAsync(buffer.AsMemory(used), ct);
            if (r.MessageType == WebSocketMessageType.Close)
            {
                return null;
            }
            used += r.Count;
            if (r.EndOfMessage)
            {
                return r.MessageType == WebSocketMessageType.Text ? Encoding.UTF8.GetString(buffer, 0, used) : "";
            }
        }
    }

    /// <summary>Sends from a queue, one writer, so the matchmaker never waits on a slow connection.</summary>
    private sealed class SocketClient(WebSocket ws) : IQueueClient
    {
        private readonly Channel<string> _out = Channel.CreateUnbounded<string>(new UnboundedChannelOptions { SingleReader = true });
        public bool Closing { get; private set; }

        public void Send(object message) => _out.Writer.TryWrite(JsonSerializer.Serialize(message, Json));

        public void Close(string why, string line)
        {
            Send(new { op = "closed", why, message = line });
            Closing = true;
            _out.Writer.TryComplete();
        }

        public void Complete() => _out.Writer.TryComplete();

        public async Task WriteAsync(CancellationToken ct)
        {
            await foreach (var text in _out.Reader.ReadAllAsync(ct))
            {
                if (ws.State != WebSocketState.Open)
                {
                    return;
                }
                await ws.SendAsync(Encoding.UTF8.GetBytes(text), WebSocketMessageType.Text, true, ct);
            }
            if (Closing && ws.State == WebSocketState.Open)
            {
                using var soon = CancellationTokenSource.CreateLinkedTokenSource(ct);
                soon.CancelAfter(TimeSpan.FromSeconds(2));
                // The output side only: the reader is still waiting on a receive, and hears the reply.
                await ws.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "closed", soon.Token);
            }
        }
    }
}
