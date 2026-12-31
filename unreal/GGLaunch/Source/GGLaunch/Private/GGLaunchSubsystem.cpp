// HTTP calls: keys, rooms, leaderboards and saves. The room connection is in GGLaunchRoom.cpp.
#include "GGLaunchSubsystem.h"

#include "GGJson.h"
#include "GGWire.h"
#include "GenericPlatform/GenericPlatformHttp.h"
#include "HttpModule.h"
#include "Interfaces/IHttpRequest.h"
#include "Interfaces/IHttpResponse.h"
#include "Misc/FileHelper.h"
#include "Misc/Guid.h"
#include "Misc/Paths.h"

void UGGLaunchSubsystem::Request(const FString& Verb, const FString& Path, const FString& Body, bool bAsPlayer, FReply Done)
{
	const TSharedRef<IHttpRequest, ESPMode::ThreadSafe> Http = FHttpModule::Get().CreateRequest();
	Http->SetURL(Base() + Path);
	Http->SetVerb(Verb);
	Http->SetTimeout(10.0f);
	if (!Body.IsEmpty())
	{
		Http->SetHeader(TEXT("Content-Type"), TEXT("application/json"));
		Http->SetContentAsString(Body);
	}
	if (!Key.IsEmpty())
	{
		Http->SetHeader(TEXT("X-GG-Key"), Key);
	}
	if (bAsPlayer)
	{
		Http->SetHeader(TEXT("X-GG-Player"), PlayerId());
	}

	// Completes on the game thread.
	Http->OnProcessRequestComplete().BindWeakLambda(this, [this, Done](FHttpRequestPtr, FHttpResponsePtr Response, bool bConnected)
	{
		const int32 Status = Response.IsValid() ? Response->GetResponseCode() : 0;
		if (!bConnected || Status == 0)
		{
			Done(false, nullptr, FString(), MakeError(TEXT("network"), TEXT("Could not reach the server"),
				TEXT("Check your connection and that BaseUrl points at the GG Launch server, then retry.")));
			return;
		}
		if (Status == 204)
		{
			Done(true, nullptr, FString(), FGGError());
			return;
		}
		const FString Text = Response->GetContentAsString();
		const TSharedPtr<FJsonObject> Reply = GGJson::Parse(Text);
		if (Status >= 200 && Status < 300 && Reply.IsValid())
		{
			Done(true, Reply, Text, FGGError());
			return;
		}
		const TSharedPtr<FJsonObject> Failure = GGJson::Object(Reply, TEXT("error"));
		FString Code = GGJson::Str(Failure, TEXT("code"));
		FString Message = GGJson::Str(Failure, TEXT("message"));
		FString Hint = GGJson::Str(Failure, TEXT("hint"));
		const FString Docs = GGJson::Str(Failure, TEXT("docs"));
		if (Code.IsEmpty())
		{
			Code = FString::Printf(TEXT("http_%d"), Status);
			Message = FString::Printf(TEXT("Request failed (%d)"), Status);
			Hint = TEXT("Check the request against ") + Base() + TEXT("/llms.txt.");
		}
		Done(false, nullptr, Text, MakeError(Code, Message, Hint, Docs));
	});
	Http->ProcessRequest();
}

void UGGLaunchSubsystem::CreateDevKey(const FGGDevKeyDone& OnDone)
{
	Request(TEXT("POST"), GGWire::DevKeyPath, FString(), false,
		[OnDone](bool bSuccess, const TSharedPtr<FJsonObject>& DevKey, const FString&, const FGGError& Error)
	{
		FGGDevKey Result;
		Result.ProjectId = GGJson::Str(DevKey, TEXT("projectId"));
		Result.PublicKey = GGJson::Str(DevKey, TEXT("publicKey"));
		Result.SecretKey = GGJson::Str(DevKey, TEXT("secretKey"));
		Result.ClaimUrl = GGJson::Str(DevKey, TEXT("claimUrl"));
		Result.ExpiresAt = GGJson::Str(DevKey, TEXT("expiresAt"));
		OnDone.ExecuteIfBound(bSuccess, Result, Error);
	});
}

void UGGLaunchSubsystem::CreateRoom(const FGGRoomDone& OnDone, int32 MaxPlayers, bool bLasting)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, FGGRoom(), Missing);
		return;
	}
	const FString Body = GGWire::Fill(GGWire::CreateRoomBody, { GGJson::Quote(Key), FString::FromInt(MaxPlayers), bLasting ? TEXT("true") : TEXT("false") });
	Request(TEXT("POST"), GGWire::RoomsPath, Body, true,
		[OnDone](bool bSuccess, const TSharedPtr<FJsonObject>& Room, const FString&, const FGGError& Error)
	{
		FGGRoom Result;
		Result.Code = GGJson::Str(Room, TEXT("code"));
		Result.InviteUrl = GGJson::Str(Room, TEXT("inviteUrl"));
		Result.MaxPlayers = static_cast<int32>(GGJson::Long(Room, TEXT("maxPlayers")));
		OnDone.ExecuteIfBound(bSuccess, Result, Error);
	});
}

void UGGLaunchSubsystem::SubmitScore(const FString& Board, int64 Score, const FString& Name, const FGGScoreDone& OnDone, const FString& Order)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, FGGScoreResult(), Missing);
		return;
	}
	const FString Body = GGWire::Fill(GGWire::ScoreBody, { LexToString(Score), GGJson::Quote(Name), GGJson::Quote(Order) });
	Request(TEXT("POST"), GGWire::Fill(GGWire::ScorePath, { FGenericPlatformHttp::UrlEncode(Board) }), Body, true,
		[OnDone](bool bSuccess, const TSharedPtr<FJsonObject>& Ranking, const FString&, const FGGError& Error)
	{
		FGGScoreResult Result;
		Result.Board = GGJson::Str(Ranking, TEXT("board"));
		Result.Order = GGJson::Str(Ranking, TEXT("order"));
		Result.bRanked = GGJson::MaybeLong(Ranking, TEXT("rank"), Result.Rank);
		GGJson::MaybeLong(Ranking, TEXT("best"), Result.Best);
		Result.bImproved = GGJson::Bool(Ranking, TEXT("improved"));
		OnDone.ExecuteIfBound(bSuccess, Result, Error);
	});
}

void UGGLaunchSubsystem::GetLeaderboard(const FString& Board, const FGGLeaderboardDone& OnDone, int32 Limit)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, FGGLeaderboard(), Missing);
		return;
	}
	Request(TEXT("GET"), GGWire::Fill(GGWire::BoardPath, { FGenericPlatformHttp::UrlEncode(Board), FString::FromInt(Limit) }), FString(), true,
		[OnDone](bool bSuccess, const TSharedPtr<FJsonObject>& Top, const FString&, const FGGError& Error)
	{
		FGGLeaderboard Result;
		Result.Board = GGJson::Str(Top, TEXT("board"));
		Result.Order = GGJson::Str(Top, TEXT("order"));
		Result.Total = GGJson::Long(Top, TEXT("total"));
		for (const TSharedPtr<FJsonObject>& Row : GGJson::Objects(Top, TEXT("entries")))
		{
			FGGEntry& Entry = Result.Entries.AddDefaulted_GetRef();
			Entry.Id = GGJson::Str(Row, TEXT("id"));
			Entry.Rank = GGJson::Long(Row, TEXT("rank"));
			Entry.Name = GGJson::Str(Row, TEXT("name"));
			Entry.Score = GGJson::Long(Row, TEXT("score"));
			Entry.At = GGJson::Str(Row, TEXT("at"));
		}
		const TSharedPtr<FJsonObject> Mine = GGJson::Object(Top, TEXT("me"));
		Result.bHasMe = Mine.IsValid();
		Result.Me.Rank = GGJson::Long(Mine, TEXT("rank"));
		Result.Me.Name = GGJson::Str(Mine, TEXT("name"));
		Result.Me.Score = GGJson::Long(Mine, TEXT("score"));
		OnDone.ExecuteIfBound(bSuccess, Result, Error);
	});
}

void UGGLaunchSubsystem::Save(const FString& Slot, const FString& DataJson, const FGGSaveDone& OnDone)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, Missing);
		return;
	}
	const FString Body = GGWire::Fill(GGWire::SaveBody, { DataJson.IsEmpty() ? FString(TEXT("null")) : DataJson });
	Request(TEXT("PUT"), GGWire::Fill(GGWire::SavePath, { FGenericPlatformHttp::UrlEncode(Slot) }), Body, true,
		[OnDone](bool bSuccess, const TSharedPtr<FJsonObject>&, const FString&, const FGGError& Error)
	{
		OnDone.ExecuteIfBound(bSuccess, Error);
	});
}

void UGGLaunchSubsystem::Load(const FString& Slot, const FGGLoadDone& OnDone)
{
	FGGError Missing;
	if (!CheckKey(Missing))
	{
		OnDone.ExecuteIfBound(false, FString(), Missing);
		return;
	}
	Request(TEXT("GET"), GGWire::Fill(GGWire::LoadPath, { FGenericPlatformHttp::UrlEncode(Slot) }), FString(), true,
		[OnDone](bool bSuccess, const TSharedPtr<FJsonObject>&, const FString& SavedText, const FGGError& Error)
	{
		// An empty slot answers 204: no text, so no data.
		OnDone.ExecuteIfBound(bSuccess, bSuccess ? GGJson::Raw(SavedText, TEXT("data")) : FString(), Error);
	});
}

bool UGGLaunchSubsystem::CheckKey(FGGError& OutError) const
{
	if (!Key.IsEmpty())
	{
		return true;
	}
	OutError = MakeError(TEXT("missing_key"), TEXT("API key required"),
		TEXT("Set Key to your public key (pk_...); get a free dev key with CreateDevKey."));
	return false;
}

FGGError UGGLaunchSubsystem::MakeError(const FString& Code, const FString& Message, const FString& Hint, const FString& Docs) const
{
	FGGError Error;
	Error.Code = Code;
	Error.Message = Message;
	Error.Hint = Hint;
	Error.Docs = Docs.IsEmpty() ? Base() + TEXT("/docs/errors.html#") + Code : Docs;
	return Error;
}

FString UGGLaunchSubsystem::Base() const
{
	FString Result = BaseUrl.IsEmpty() ? FString(TEXT("https://api.gglaunch.dev")) : BaseUrl;
	while (Result.EndsWith(TEXT("/")))
	{
		Result.LeftChopInline(1);
	}
	return Result;
}

// The anonymous player id: counts monthly players and owns this player's scores and saves. Keep it private.
FString UGGLaunchSubsystem::PlayerId() const
{
	const FString File = FPaths::ProjectSavedDir() / TEXT("GGLaunch") / TEXT("pid.txt");
	FString Saved;
	if (FFileHelper::LoadFileToString(Saved, *File))
	{
		Saved.TrimStartAndEndInline();
		if (Saved.Len() >= 8 && Saved.Len() <= 64)
		{
			return Saved;
		}
	}
	// Kept in memory too, so the id stays the same where the file cannot be written.
	static const FString Fresh = FGuid::NewGuid().ToString(EGuidFormats::Digits);
	FFileHelper::SaveStringToFile(Fresh, *File);
	return Fresh;
}
