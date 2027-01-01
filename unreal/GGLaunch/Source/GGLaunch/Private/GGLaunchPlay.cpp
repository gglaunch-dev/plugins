// Host tools, ping and the fair-play helpers (dice, cards, turns). The server decides; this only sends and receives.
#include "GGLaunchSubsystem.h"

#include "GGJson.h"
#include "GGWire.h"
#include "HAL/PlatformTime.h"
#include "IWebSocket.h"

namespace GGPlay
{
	constexpr float PingTimeoutSeconds = 5.0f;

	static TArray<FString> Strings(const TSharedPtr<FJsonObject>& From, const TCHAR* Name)
	{
		TArray<FString> Result;
		if (From.IsValid())
		{
			From->TryGetStringArrayField(Name, Result);
		}
		return Result;
	}

	static TArray<int32> Numbers(const TSharedPtr<FJsonObject>& From, const TCHAR* Name)
	{
		TArray<int32> Result;
		const TArray<TSharedPtr<FJsonValue>>* Values = nullptr;
		if (From.IsValid() && From->TryGetArrayField(Name, Values))
		{
			for (const TSharedPtr<FJsonValue>& Value : *Values)
			{
				Result.Add(Value.IsValid() ? static_cast<int32>(Value->AsNumber()) : 0);
			}
		}
		return Result;
	}

	/** A JSON array of strings. */
	static FString List(const TArray<FString>& Values)
	{
		TArray<FString> Quoted;
		for (const FString& Value : Values)
		{
			Quoted.Add(GGJson::Quote(Value));
		}
		return TEXT("[") + FString::Join(Quoted, TEXT(",")) + TEXT("]");
	}
}

void UGGLaunchSubsystem::HandlePlayFrame(const FString& Type, const TSharedPtr<FJsonObject>& Frame)
{
	if (Type == TEXT("welcome"))
	{
		bRoomOpen = GGJson::Bool(Frame, TEXT("open"));
		TurnPlayer.Reset(); // a turn frame follows when turns are running
	}
	else if (Type == TEXT("open"))
	{
		bRoomOpen = GGJson::Bool(Frame, TEXT("open"));
		OnOpen.Broadcast(bRoomOpen);
	}
	else if (Type == TEXT("rolled"))
	{
		FGGRoll Result;
		Result.From = GGJson::Str(Frame, TEXT("from"));
		Result.Sides = static_cast<int32>(GGJson::Long(Frame, TEXT("sides")));
		Result.Results = GGPlay::Numbers(Frame, TEXT("results"));
		Result.Tag = GGJson::Str(Frame, TEXT("tag"));
		Result.Seq = GGJson::Long(Frame, TEXT("seq"));
		OnRolled.Broadcast(Result);
	}
	else if (Type == TEXT("cards"))
	{
		OnCards.Broadcast(GGJson::Str(Frame, TEXT("deck")), GGPlay::Strings(Frame, TEXT("cards")));
	}
	else if (Type == TEXT("deck"))
	{
		FGGDeck Result;
		Result.Deck = GGJson::Str(Frame, TEXT("deck"));
		Result.Left = static_cast<int32>(GGJson::Long(Frame, TEXT("left")));
		Result.Table = GGPlay::Strings(Frame, TEXT("table"));
		const TSharedPtr<FJsonObject> Hands = GGJson::Object(Frame, TEXT("hands"));
		if (Hands.IsValid())
		{
			for (const auto& Hand : Hands->Values)
			{
				const FString Holder(*Hand.Key);
				Result.Hands.Add(Holder, static_cast<int32>(GGJson::Long(Hands, *Holder)));
			}
		}
		OnDeck.Broadcast(Result);
	}
	else if (Type == TEXT("turn"))
	{
		FGGTurn Result;
		Result.Player = GGJson::Str(Frame, TEXT("player"));
		Result.N = static_cast<int32>(GGJson::Long(Frame, TEXT("n")));
		Result.EndsAt = GGJson::Long(Frame, TEXT("endsAt"));
		Result.Reason = GGJson::Str(Frame, TEXT("reason"));
		TurnPlayer = Result.Player;
		OnTurn.Broadcast(Result);
	}
	else if (Type == TEXT("pong"))
	{
		TPair<FGGPingDone, double> Waiting;
		if (Pings.RemoveAndCopyValue(static_cast<int32>(GGJson::Long(Frame, TEXT("n"))), Waiting))
		{
			const int32 Milliseconds = static_cast<int32>((FPlatformTime::Seconds() - Waiting.Value) * 1000.0);
			Waiting.Key.ExecuteIfBound(true, Milliseconds, FGGError());
		}
	}
}

void UGGLaunchSubsystem::Ping(const FGGPingDone& OnDone)
{
	if (Phase != EPhase::Open || !Socket.IsValid())
	{
		OnDone.ExecuteIfBound(false, 0, MakeError(TEXT("closed"), TEXT("Connection is closed"), TEXT("Ping after JoinRoom succeeds, or after OnReconnected.")));
		return;
	}
	const int32 Number = ++PingNumber;
	Pings.Add(Number, TPair<FGGPingDone, double>(OnDone, FPlatformTime::Seconds()));
	Socket->Send(GGWire::Fill(GGWire::PingFrame, { FString::FromInt(Number) }));
	FTSTicker::GetCoreTicker().AddTicker(FTickerDelegate::CreateWeakLambda(this, [this, Number](float)
	{
		TPair<FGGPingDone, double> Waiting;
		if (Pings.RemoveAndCopyValue(Number, Waiting))
		{
			Waiting.Key.ExecuteIfBound(false, 0, MakeError(TEXT("timeout"), TEXT("Ping timed out"), TEXT("The connection may be dead; call Leave and JoinRoom again.")));
		}
		return false; // once
	}), GGPlay::PingTimeoutSeconds);
}

void UGGLaunchSubsystem::FailPings()
{
	TMap<int32, TPair<FGGPingDone, double>> Waiting = MoveTemp(Pings);
	Pings.Reset();
	for (const auto& Ping : Waiting)
	{
		Ping.Value.Key.ExecuteIfBound(false, 0, MakeError(TEXT("closed"), TEXT("Connection is closed"), TEXT("Join again with JoinRoom.")));
	}
}

bool UGGLaunchSubsystem::HostOnly(const TCHAR* What, const TCHAR* Code)
{
	if (Me.bHost)
	{
		return true;
	}
	OnError.Broadcast(MakeError(Code, TEXT("Host only"), FString::Printf(TEXT("Only the host may %s; check GetMe first, or ask the host to do it."), What)));
	return false;
}

bool UGGLaunchSubsystem::Kick(const FString& TargetId)
{
	return HostOnly(TEXT("kick players"), TEXT("forbidden")) && SendFrame(GGWire::Fill(GGWire::KickFrame, { GGJson::Quote(TargetId) }));
}

bool UGGLaunchSubsystem::Ban(const FString& TargetId)
{
	return HostOnly(TEXT("ban players"), TEXT("not_host")) && SendFrame(GGWire::Fill(GGWire::BanFrame, { GGJson::Quote(TargetId) }));
}

bool UGGLaunchSubsystem::SetOpen(bool bOpen)
{
	return HostOnly(TEXT("open or close matching"), TEXT("bad_message"))
		&& SendFrame(GGWire::Fill(GGWire::OpenFrame, { bOpen ? TEXT("true") : TEXT("false") }));
}

bool UGGLaunchSubsystem::Roll(int32 Sides, int32 Count, const FString& Tag)
{
	return SendFrame(GGWire::Fill(GGWire::RollFrame, { FString::FromInt(Sides), FString::FromInt(Count), GGJson::Quote(Tag) }));
}

bool UGGLaunchSubsystem::CreateDeck(const FString& Deck, const FString& Preset, const FString& Draw)
{
	return HostOnly(TEXT("create a deck"), TEXT("not_host"))
		&& SendFrame(GGWire::Fill(GGWire::DeckPresetFrame, { GGJson::Quote(Deck), GGJson::Quote(Preset), GGJson::Quote(Draw) }));
}

bool UGGLaunchSubsystem::CreateCustomDeck(const FString& Deck, const TArray<FString>& Cards, const FString& Draw)
{
	return HostOnly(TEXT("create a deck"), TEXT("not_host"))
		&& SendFrame(GGWire::Fill(GGWire::DeckCardsFrame, { GGJson::Quote(Deck), GGPlay::List(Cards), GGJson::Quote(Draw) }));
}

bool UGGLaunchSubsystem::Deal(const FString& Deck, const FString& To, int32 Count)
{
	return HostOnly(TEXT("deal cards"), TEXT("not_host"))
		&& SendFrame(GGWire::Fill(GGWire::DealFrame, { GGJson::Quote(Deck), GGJson::Quote(To), FString::FromInt(Count) }));
}

bool UGGLaunchSubsystem::DrawCards(const FString& Deck, int32 Count)
{
	return SendFrame(GGWire::Fill(GGWire::DrawFrame, { GGJson::Quote(Deck), FString::FromInt(Count) }));
}

bool UGGLaunchSubsystem::PlayCards(const FString& Deck, const TArray<FString>& Cards, const FString& To)
{
	return SendFrame(GGWire::Fill(GGWire::PlayFrame, { GGJson::Quote(Deck), GGPlay::List(Cards), GGJson::Quote(To) }));
}

bool UGGLaunchSubsystem::ShuffleDeck(const FString& Deck, bool bCollect)
{
	return HostOnly(TEXT("shuffle"), TEXT("not_host"))
		&& SendFrame(GGWire::Fill(GGWire::ShuffleFrame, { GGJson::Quote(Deck), bCollect ? TEXT("true") : TEXT("false") }));
}

bool UGGLaunchSubsystem::GetHand(const FString& Deck)
{
	return SendFrame(GGWire::Fill(GGWire::HandFrame, { GGJson::Quote(Deck) }));
}

bool UGGLaunchSubsystem::StartTurns(const TArray<FString>& Order, int32 Seconds)
{
	const FString OrderPart = Order.IsEmpty() ? FString() : GGWire::Fill(GGWire::TurnOrderPart, { GGPlay::List(Order) });
	const FString SecondsPart = Seconds > 0 ? GGWire::Fill(GGWire::TurnSecondsPart, { FString::FromInt(Seconds) }) : FString();
	return HostOnly(TEXT("start turns"), TEXT("not_host")) && SendFrame(GGWire::Fill(GGWire::TurnsStartFrame, { OrderPart, SecondsPart }));
}

bool UGGLaunchSubsystem::EndTurn()
{
	return SendFrame(GGWire::TurnsEndFrame);
}

bool UGGLaunchSubsystem::StopTurns()
{
	return HostOnly(TEXT("stop turns"), TEXT("not_host")) && SendFrame(GGWire::TurnsStopFrame);
}
