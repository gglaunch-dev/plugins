// The room connection: join, events, sends, and resume after a dropped connection. All on the game thread.
#include "GGLaunchSubsystem.h"

#include "GGJson.h"
#include "GGWire.h"
#include "GenericPlatform/GenericPlatformHttp.h"
#include "HAL/PlatformTime.h"
#include "IWebSocket.h"
#include "Modules/ModuleManager.h"
#include "WebSocketsModule.h"

namespace
{
	constexpr double JoinTimeoutSeconds = 10.0;
	constexpr double AttemptTimeoutSeconds = 5.0;
	constexpr double GraceSeconds = 30.0;
	constexpr int32 QueueCap = 50;
	constexpr double Backoff[] = { 0.5, 1.0, 2.0, 4.0 };

	FGGPlayer ReadPlayer(const TSharedPtr<FJsonObject>& Player)
	{
		FGGPlayer Result;
		Result.Id = GGJson::Str(Player, TEXT("id"));
		Result.Name = GGJson::Str(Player, TEXT("name"));
		Result.bHost = GGJson::Bool(Player, TEXT("host"));
		Result.bAway = GGJson::Bool(Player, TEXT("away"));
		Result.Ref = GGJson::Str(Player, TEXT("ref"));
		return Result;
	}
}

void UGGLaunchSubsystem::Initialize(FSubsystemCollectionBase& Collection)
{
	Super::Initialize(Collection);
	FModuleManager::Get().LoadModuleChecked<FWebSocketsModule>(TEXT("WebSockets"));
	TickHandle = FTSTicker::GetCoreTicker().AddTicker(FTickerDelegate::CreateUObject(this, &UGGLaunchSubsystem::Tick), 0.1f);
}

void UGGLaunchSubsystem::Deinitialize()
{
	FTSTicker::GetCoreTicker().RemoveTicker(TickHandle);
	// The game is closing: leave quietly, without events.
	if (Socket.IsValid() && Phase == EPhase::Open)
	{
		Socket->Send(GGWire::ByeFrame);
	}
	DropSocket(1000, TEXT("leave"));
	Phase = EPhase::Idle;
	++JoinSerial;
	Super::Deinitialize();
}

bool UGGLaunchSubsystem::IsInRoom() const
{
	return Phase == EPhase::Open || Phase == EPhase::Waiting || Phase == EPhase::Resuming;
}

bool UGGLaunchSubsystem::IsReconnecting() const
{
	return Phase == EPhase::Waiting || Phase == EPhase::Resuming;
}

void UGGLaunchSubsystem::JoinRoom(const FString& Code, const FString& Name, const FGGJoinDone& OnDone)
{
	if (Phase != EPhase::Idle)
	{
		OnDone.ExecuteIfBound(false, FGGPlayer(), MakeError(TEXT("already_joined"), TEXT("Already in a room"),
			TEXT("Call Leave before joining another room.")));
		return;
	}
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, FGGPlayer(), Missing);
		return;
	}
	Phase = EPhase::Joining;
	JoinDone = OnDone;
	Deadline = 0; // set when the socket opens
	bKicked = false;
	Queue.Reset();
	Me = FGGPlayer();
	Players.Reset();
	State.Reset();
	RoomCode = Code.TrimStartAndEnd().ToUpper();

	const FString Path = FGenericPlatformHttp::UrlEncode(RoomCode);
	const FString Public = FGenericPlatformHttp::UrlEncode(Key);
	const FString Pid = FGenericPlatformHttp::UrlEncode(PlayerId());
	const FString JoinPath = GGWire::Fill(GGWire::JoinPath, { Path, FGenericPlatformHttp::UrlEncode(Name), Public, Pid });
	const int32 Serial = ++JoinSerial;

	// Looking the room up first gets not_found, room_full and plan_limit back with their hints.
	Request(TEXT("GET"), GGWire::Fill(GGWire::RoomInfoPath, { Path, Public, Pid }), FString(), false,
		[this, Serial, JoinPath](bool bSuccess, const TSharedPtr<FJsonObject>& Info, const FString&, const FGGError& Error)
	{
		if (Serial != JoinSerial)
		{
			return; // cancelled by Leave
		}
		if (!bSuccess)
		{
			FailJoin(Error);
			return;
		}
		if (!GGJson::Bool(Info, TEXT("open")))
		{
			const FString Full = FString::Printf(TEXT("Room is full (max %lld)"), GGJson::Long(Info, TEXT("maxPlayers")));
			FailJoin(MakeError(TEXT("room_full"), Full, Full + TEXT(". Create a new room with CreateRoom, or one with a higher MaxPlayers (2-8).")));
			return;
		}
		SocketUrl = TEXT("ws") + Base().RightChop(4) + JoinPath; // http to ws, https to wss
		OpenSocket(SocketUrl, JoinTimeoutSeconds);
	});
}

void UGGLaunchSubsystem::Leave()
{
	if (Phase == EPhase::Idle)
	{
		return;
	}
	if (Phase == EPhase::Joining)
	{
		++JoinSerial;
		FailJoin(MakeError(TEXT("closed"), TEXT("Join was cancelled"), TEXT("Leave was called while joining.")));
		return;
	}
	if (Phase == EPhase::Open && Socket.IsValid())
	{
		Socket->Send(GGWire::ByeFrame); // tells the server this is not a dropped connection
	}
	DropSocket(1000, TEXT("leave"));
	Finish(1000, TEXT("leave"));
}

bool UGGLaunchSubsystem::Send(const FString& DataJson)
{
	return SendFrame(GGWire::Fill(GGWire::MsgFrame, { DataJson.IsEmpty() ? FString(TEXT("null")) : DataJson }));
}

bool UGGLaunchSubsystem::SendTo(const FString& TargetId, const FString& DataJson)
{
	return SendFrame(GGWire::Fill(GGWire::ToFrame, { GGJson::Quote(TargetId), DataJson.IsEmpty() ? FString(TEXT("null")) : DataJson }));
}

bool UGGLaunchSubsystem::SetState(const FString& DataJson)
{
	if (!Me.bHost)
	{
		OnError.Broadcast(MakeError(TEXT("forbidden"), TEXT("Host only"), TEXT("Only the host may set state; check GetMe first, or ask the host to do it.")));
		return false;
	}
	return SendFrame(GGWire::Fill(GGWire::StateFrame, { DataJson.IsEmpty() ? FString(TEXT("null")) : DataJson }));
}

bool UGGLaunchSubsystem::SendFrame(const FString& Frame)
{
	if (Phase == EPhase::Open && Socket.IsValid())
	{
		Socket->Send(Frame);
		return true;
	}
	if (IsReconnecting())
	{
		// Keep the newest frames and send them after the resume.
		Queue.Add(Frame);
		if (Queue.Num() > QueueCap)
		{
			Queue.RemoveAt(0);
		}
		return true;
	}
	OnError.Broadcast(MakeError(TEXT("closed"), TEXT("Not connected to a room"), TEXT("Wait for JoinRoom to succeed before sending.")));
	return false;
}

void UGGLaunchSubsystem::OpenSocket(const FString& Url, double TimeoutSeconds)
{
	FWebSocketsModule& WebSockets = FModuleManager::Get().LoadModuleChecked<FWebSocketsModule>(TEXT("WebSockets"));
	Socket = WebSockets.CreateWebSocket(Url, FString());
	Deadline = FPlatformTime::Seconds() + TimeoutSeconds;
	const int32 Serial = ++SocketSerial;

	// Bound before Connect; all of these arrive on the game thread.
	Socket->OnMessage().AddWeakLambda(this, [this, Serial](const FString& Text)
	{
		if (Serial == SocketSerial)
		{
			HandleFrame(Text);
		}
	});
	Socket->OnClosed().AddWeakLambda(this, [this, Serial](int32 CloseCode, const FString& Reason, bool)
	{
		if (Serial == SocketSerial)
		{
			HandleClosed(CloseCode, Reason);
		}
	});
	Socket->OnConnectionError().AddWeakLambda(this, [this, Serial](const FString&)
	{
		if (Serial == SocketSerial)
		{
			HandleClosed(1006, FString());
		}
	});
	Socket->Connect();
}

void UGGLaunchSubsystem::DropSocket(int32 CloseCode, const FString& Reason)
{
	++SocketSerial;
	if (Socket.IsValid())
	{
		// The WebSockets module keeps the socket alive until the close has gone out.
		const TSharedPtr<IWebSocket> Old = Socket;
		Socket.Reset();
		Old->Close(CloseCode, Reason);
	}
}

bool UGGLaunchSubsystem::Tick(float)
{
	const double Now = FPlatformTime::Seconds();
	if (Phase == EPhase::Waiting && Now >= NextTryAt)
	{
		Phase = EPhase::Resuming;
		OpenSocket(SocketUrl + GGWire::Fill(GGWire::ResumeSuffix, { FGenericPlatformHttp::UrlEncode(ResumeToken) }), AttemptTimeoutSeconds);
	}
	else if (Phase == EPhase::Joining && Socket.IsValid() && Now >= Deadline)
	{
		FailJoin(MakeError(TEXT("timeout"), TEXT("Timed out joining the room"), TEXT("The server did not answer in 10 seconds; retry JoinRoom.")));
	}
	else if (Phase == EPhase::Resuming && Now >= Deadline)
	{
		DropSocket(1000, TEXT("timeout"));
		ScheduleRetry();
	}
	return true;
}

void UGGLaunchSubsystem::HandleFrame(const FString& Text)
{
	const TSharedPtr<FJsonObject> Frame = GGJson::Parse(Text);
	const FString Type = GGJson::Str(Frame, TEXT("t"));
	HandlePlayFrame(Type, Frame); // before the callbacks below, so they see its values
	if (Type == TEXT("welcome"))
	{
		Me = ReadPlayer(GGJson::Object(Frame, TEXT("you")));
		Players.Reset();
		for (const TSharedPtr<FJsonObject>& Player : GGJson::Objects(Frame, TEXT("players")))
		{
			Players.Add(ReadPlayer(Player));
		}
		State = GGJson::Raw(Text, TEXT("state"));
		if (State == TEXT("null"))
		{
			State.Reset();
		}
		ResumeToken = GGJson::Str(Frame, TEXT("resumeToken"));
		const EPhase Before = Phase;
		Phase = EPhase::Open;
		if (Before == EPhase::Joining)
		{
			const FGGJoinDone Done = JoinDone;
			JoinDone.Unbind();
			Done.ExecuteIfBound(true, Me, FGGError());
		}
		else if (Before == EPhase::Resuming)
		{
			for (const FString& Queued : Queue)
			{
				Socket->Send(Queued);
			}
			Queue.Reset();
			OnReconnected.Broadcast();
		}
	}
	else if (Type == TEXT("joined"))
	{
		const FGGPlayer Joined = ReadPlayer(GGJson::Object(Frame, TEXT("player")));
		Players.Add(Joined);
		OnJoin.Broadcast(Joined);
	}
	else if (Type == TEXT("left"))
	{
		const FString Id = GGJson::Str(Frame, TEXT("id"));
		const FString Reason = GGJson::Str(Frame, TEXT("reason"));
		Players.RemoveAll([&Id](const FGGPlayer& Player) { return Player.Id == Id; });
		OnLeave.Broadcast(Id, Reason);
	}
	else if (Type == TEXT("away"))
	{
		const FString Id = GGJson::Str(Frame, TEXT("id"));
		for (FGGPlayer& Player : Players)
		{
			Player.bAway = Player.bAway || Player.Id == Id;
		}
		OnAway.Broadcast(Id);
	}
	else if (Type == TEXT("back"))
	{
		const FString Id = GGJson::Str(Frame, TEXT("id"));
		for (FGGPlayer& Player : Players)
		{
			Player.bAway = Player.bAway && Player.Id != Id;
		}
		OnBack.Broadcast(Id);
	}
	else if (Type == TEXT("host"))
	{
		const FString Id = GGJson::Str(Frame, TEXT("id"));
		for (FGGPlayer& Player : Players)
		{
			Player.bHost = Player.Id == Id;
		}
		Me.bHost = Me.Id == Id;
		OnHost.Broadcast(Id);
	}
	else if (Type == TEXT("msg"))
	{
		OnMessage.Broadcast(GGJson::Raw(Text, TEXT("data")), GGJson::Str(Frame, TEXT("from")));
	}
	else if (Type == TEXT("state"))
	{
		State = GGJson::Raw(Text, TEXT("data"));
		OnState.Broadcast(State);
	}
	else if (Type == TEXT("kicked"))
	{
		bKicked = true;
	}
	else if (Type == TEXT("error"))
	{
		const FGGError Error = MakeError(GGJson::Str(Frame, TEXT("code")), GGJson::Str(Frame, TEXT("message")),
			GGJson::Str(Frame, TEXT("hint")), GGJson::Str(Frame, TEXT("docs")));
		if (Phase == EPhase::Joining)
		{
			FailJoin(Error);
		}
		else
		{
			OnError.Broadcast(Error);
		}
	}
}

void UGGLaunchSubsystem::HandleClosed(int32 CloseCode, const FString& Reason)
{
	++SocketSerial;
	Socket.Reset();
	if (Phase == EPhase::Joining)
	{
		FailJoin(MakeError(TEXT("connection_failed"), FString::Printf(TEXT("Could not join the room (close code %d)"), CloseCode),
			TEXT("Check the nickname (1 to 16 characters) and that the project's allowed origins list is empty (a list refuses this plugin), then retry; the room may also have just filled or closed.")));
	}
	else if (Phase == EPhase::Resuming)
	{
		ScheduleRetry();
	}
	else if (bKicked || CloseCode == 4001 || CloseCode == 1008 || (CloseCode == 1001 && Reason == TEXT("room expired")))
	{
		Finish(CloseCode, Reason); // kicked, rate limited or the room ended: no resume
	}
	else if (Phase == EPhase::Open)
	{
		DroppedAt = FPlatformTime::Seconds();
		Attempt = 0;
		ScheduleRetry();
		OnReconnecting.Broadcast();
	}
}

void UGGLaunchSubsystem::ScheduleRetry()
{
	const double Delay = Backoff[FMath::Min(Attempt, static_cast<int32>(UE_ARRAY_COUNT(Backoff)) - 1)];
	const double Now = FPlatformTime::Seconds();
	if (Now - DroppedAt + Delay > GraceSeconds)
	{
		const FGGError Error = MakeError(TEXT("resume_failed"), TEXT("Could not reconnect before the server released your seat"),
			TEXT("Call JoinRoom again to take a new seat, and check the player's network connection."));
		Phase = EPhase::Waiting;
		NextTryAt = TNumericLimits<double>::Max();
		OnError.Broadcast(Error);
		if (Phase == EPhase::Waiting) // a handler may have called Leave
		{
			Finish(1006, TEXT("reconnect failed"));
		}
		return;
	}
	++Attempt;
	NextTryAt = Now + Delay;
	Phase = EPhase::Waiting;
}

void UGGLaunchSubsystem::FailJoin(const FGGError& Error)
{
	DropSocket(1000, TEXT("abort"));
	Phase = EPhase::Idle;
	const FGGJoinDone Done = JoinDone;
	JoinDone.Unbind();
	Done.ExecuteIfBound(false, FGGPlayer(), Error);
}

void UGGLaunchSubsystem::Finish(int32 CloseCode, const FString& Reason)
{
	const FString Why = Reason; // the caller's string may belong to the socket
	Phase = EPhase::Idle;
	Queue.Reset();
	ResumeToken.Reset();
	TurnPlayer.Reset();
	bRoomOpen = false;
	FailPings();
	OnClose.Broadcast(CloseCode, Why);
}
