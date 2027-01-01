// Quick match and shared game data.
#include "GGLaunchSubsystem.h"

#include "GGJson.h"
#include "GGWire.h"
#include "GenericPlatform/GenericPlatformHttp.h"

namespace GGMore
{
	/** "." and ".." would vanish from the URL path; "..." reaches the server, which refuses it. */
	static FString DataSegment(const FString& DataKey)
	{
		return DataKey == TEXT(".") || DataKey == TEXT("..") ? FString(TEXT("...")) : FGenericPlatformHttp::UrlEncode(DataKey);
	}

	static FGGData ReadData(const TSharedPtr<FJsonObject>& Entry)
	{
		FGGData Result;
		Result.Key = GGJson::Str(Entry, TEXT("key"));
		Result.Version = GGJson::Long(Entry, TEXT("version"));
		Result.bLocked = GGJson::Bool(Entry, TEXT("locked"));
		Result.Bytes = GGJson::Long(Entry, TEXT("bytes"));
		return Result;
	}
}

void UGGLaunchSubsystem::QuickMatch(const FString& Name, const FGGMatchDone& OnDone, const FString& Mode, int32 MaxPlayers)
{
	if (Phase != EPhase::Idle)
	{
		OnDone.ExecuteIfBound(false, false, FGGPlayer(), MakeError(TEXT("already_joined"), TEXT("Already in a room"),
			TEXT("Call Leave before joining another room.")));
		return;
	}
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, false, FGGPlayer(), Missing);
		return;
	}
	MatchDone = OnDone;
	MatchName = Name;
	MatchMode = Mode;
	MatchSize = MaxPlayers;
	MatchTries = 0;
	TryMatch();
}

void UGGLaunchSubsystem::TryMatch()
{
	Phase = EPhase::Joining; // so that Leave cancels it
	bMatched = false;
	bMatchJoining = false;
	JoinDone.BindDynamic(this, &UGGLaunchSubsystem::OnMatchJoined);
	const int32 Serial = ++JoinSerial;
	const FString Body = GGWire::Fill(GGWire::MatchBody, { GGJson::Quote(Key), GGJson::Quote(MatchMode), FString::FromInt(MatchSize) });
	Request(TEXT("POST"), GGWire::MatchPath, Body, true,
		[this, Serial](bool bSuccess, const TSharedPtr<FJsonObject>& Match, const FString&, const FGGError& Error)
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
		bMatched = GGJson::Bool(Match, TEXT("matched"));
		bMatchJoining = true;
		const FGGJoinDone Done = JoinDone;
		JoinDone.Unbind();
		Phase = EPhase::Idle;
		JoinRoom(GGJson::Str(Match, TEXT("code")), MatchName, Done);
	});
}

void UGGLaunchSubsystem::OnMatchJoined(bool bSuccess, const FGGPlayer& Joined, const FGGError& Error)
{
	// The seat went or the room ended before we got there: ask once more.
	const bool bSeatGone = Error.Code == TEXT("room_full") || Error.Code == TEXT("not_found") || Error.Code == TEXT("connection_failed");
	if (!bSuccess && bMatchJoining && bSeatGone && MatchTries == 0)
	{
		++MatchTries;
		TryMatch();
		return;
	}
	const FGGMatchDone Done = MatchDone;
	MatchDone.Unbind();
	Done.ExecuteIfBound(bSuccess, bSuccess && bMatched, Joined, Error);
}

void UGGLaunchSubsystem::GetData(const FString& DataKey, const FGGDataDone& OnDone)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, FGGData(), Missing);
		return;
	}
	Request(TEXT("GET"), GGWire::Fill(GGWire::DataPath, { GGMore::DataSegment(DataKey) }), FString(), true,
		[OnDone, DataKey](bool bSuccess, const TSharedPtr<FJsonObject>& Entry, const FString& EntryText, const FGGError& Error)
	{
		FGGData Result = GGMore::ReadData(Entry);
		Result.Key = DataKey;
		if (bSuccess)
		{
			Result.DataJson = GGJson::Raw(EntryText, TEXT("data"));
		}
		const bool bNothing = !bSuccess && Error.Code == TEXT("not_found"); // a missing key is not a failure
		OnDone.ExecuteIfBound(bSuccess || bNothing, Result, bNothing ? FGGError() : Error);
	});
}

void UGGLaunchSubsystem::SetData(const FString& DataKey, const FString& DataJson, const FGGDataDone& OnDone, int64 IfVersion)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, FGGData(), Missing);
		return;
	}
	const FString Data = DataJson.IsEmpty() ? FString(TEXT("null")) : DataJson;
	const FString Body = IfVersion < 0 ? GGWire::Fill(GGWire::DataBody, { Data }) : GGWire::Fill(GGWire::DataIfBody, { Data, LexToString(IfVersion) });
	Request(TEXT("PUT"), GGWire::Fill(GGWire::DataPath, { GGMore::DataSegment(DataKey) }), Body, true,
		[OnDone, DataJson](bool bSuccess, const TSharedPtr<FJsonObject>& Written, const FString&, const FGGError& Error)
	{
		FGGData Result = GGMore::ReadData(Written);
		if (bSuccess)
		{
			Result.DataJson = DataJson;
		}
		OnDone.ExecuteIfBound(bSuccess, Result, Error);
	});
}

void UGGLaunchSubsystem::ListData(const FGGDataListDone& OnDone, const FString& Prefix, int32 Limit)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, TArray<FGGData>(), FString(), Missing);
		return;
	}
	const FString Path = GGWire::Fill(GGWire::DataListPath, { FGenericPlatformHttp::UrlEncode(Prefix), FString::FromInt(Limit) });
	Request(TEXT("GET"), Path, FString(), true,
		[OnDone](bool bSuccess, const TSharedPtr<FJsonObject>& Page, const FString&, const FGGError& Error)
	{
		TArray<FGGData> Keys;
		for (const TSharedPtr<FJsonObject>& Entry : GGJson::Objects(Page, TEXT("keys")))
		{
			Keys.Add(GGMore::ReadData(Entry));
		}
		OnDone.ExecuteIfBound(bSuccess, Keys, GGJson::Str(Page, TEXT("next")), Error);
	});
}
