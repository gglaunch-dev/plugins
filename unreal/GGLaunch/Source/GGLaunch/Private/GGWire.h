// Every address and every JSON body or frame this plugin sends is written here and nowhere else,
// so the service's own tests can read them and check them.
#pragma once

#include "CoreMinimal.h"

namespace GGWire
{
	// HTTP and WebSocket paths.
	static const TCHAR* const DevKeyPath = TEXT("/api/v1/projects/dev");
	static const TCHAR* const RoomsPath = TEXT("/api/v1/rooms");
	static const TCHAR* const RoomInfoPath = TEXT("/api/v1/rooms/$code?key=$key&pid=$pid");
	static const TCHAR* const JoinPath = TEXT("/api/v1/rooms/$code/ws?name=$name&key=$key&pid=$pid");
	static const TCHAR* const ResumeSuffix = TEXT("&resume=$token");
	static const TCHAR* const ScorePath = TEXT("/api/v1/leaderboards/$board/scores");
	static const TCHAR* const BoardPath = TEXT("/api/v1/leaderboards/$board?limit=$limit");
	static const TCHAR* const SavePath = TEXT("/api/v1/saves/$slot");
	static const TCHAR* const LoadPath = TEXT("/api/v1/saves/$slot?empty=1");

	static const TCHAR* const MatchPath = TEXT("/api/v1/match");
	static const TCHAR* const DataPath = TEXT("/api/v1/data/$key");
	static const TCHAR* const DataListPath = TEXT("/api/v1/data?prefix=$prefix&limit=$limit");

	// HTTP bodies.
	static const TCHAR* const MatchBody = TEXT("{\"key\":$key,\"mode\":$mode,\"maxPlayers\":$maxPlayers}");
	static const TCHAR* const DataBody = TEXT("{\"data\":$data}");
	static const TCHAR* const DataIfBody = TEXT("{\"data\":$data,\"ifVersion\":$version}");
	static const TCHAR* const CreateRoomBody = TEXT("{\"key\":$key,\"maxPlayers\":$maxPlayers,\"lasting\":$lasting}");
	static const TCHAR* const ScoreBody = TEXT("{\"score\":$score,\"name\":$name,\"order\":$order}");
	static const TCHAR* const SaveBody = TEXT("{\"data\":$data}");

	// WebSocket frames, client to server.
	static const TCHAR* const MsgFrame = TEXT("{\"t\":\"msg\",\"data\":$data}");
	static const TCHAR* const ToFrame = TEXT("{\"t\":\"to\",\"target\":$target,\"data\":$data}");
	static const TCHAR* const StateFrame = TEXT("{\"t\":\"state\",\"data\":$data}");
	static const TCHAR* const ByeFrame = TEXT("{\"t\":\"bye\"}");

	static const TCHAR* const KickFrame = TEXT("{\"t\":\"kick\",\"target\":$target}");
	static const TCHAR* const BanFrame = TEXT("{\"t\":\"ban\",\"id\":$id}");
	static const TCHAR* const OpenFrame = TEXT("{\"t\":\"open\",\"open\":$open}");
	static const TCHAR* const PingFrame = TEXT("{\"t\":\"ping\",\"n\":$n}");
	static const TCHAR* const RollFrame = TEXT("{\"t\":\"roll\",\"sides\":$sides,\"count\":$count,\"tag\":$tag}");
	static const TCHAR* const DeckPresetFrame = TEXT("{\"t\":\"deck.create\",\"deck\":$deck,\"preset\":$preset,\"draw\":$draw}");
	static const TCHAR* const DeckCardsFrame = TEXT("{\"t\":\"deck.create\",\"deck\":$deck,\"cards\":$cards,\"draw\":$draw}");
	static const TCHAR* const DealFrame = TEXT("{\"t\":\"deck.deal\",\"deck\":$deck,\"to\":$to,\"count\":$count}");
	static const TCHAR* const DrawFrame = TEXT("{\"t\":\"deck.draw\",\"deck\":$deck,\"count\":$count}");
	static const TCHAR* const PlayFrame = TEXT("{\"t\":\"deck.play\",\"deck\":$deck,\"cards\":$cards,\"to\":$to}");
	static const TCHAR* const ShuffleFrame = TEXT("{\"t\":\"deck.shuffle\",\"deck\":$deck,\"collect\":$collect}");
	static const TCHAR* const HandFrame = TEXT("{\"t\":\"deck.hand\",\"deck\":$deck}");
	static const TCHAR* const TurnsStartFrame = TEXT("{\"t\":\"turns.start\"$order$seconds}");
	static const TCHAR* const TurnOrderPart = TEXT(",\"order\":$order");
	static const TCHAR* const TurnSecondsPart = TEXT(",\"seconds\":$seconds");
	static const TCHAR* const TurnsEndFrame = TEXT("{\"t\":\"turns.end\"}");
	static const TCHAR* const TurnsStopFrame = TEXT("{\"t\":\"turns.stop\"}");

	/** Replaces each $word in the template with the next value. Values are never scanned again. */
	inline FString Fill(const TCHAR* Template, const TArray<FString>& Values)
	{
		FString Result;
		int32 Used = 0;
		for (const TCHAR* Char = Template; *Char; ++Char)
		{
			if (*Char != TEXT('$'))
			{
				Result.AppendChar(*Char);
				continue;
			}
			while (FChar::IsAlpha(Char[1]))
			{
				++Char;
			}
			if (Values.IsValidIndex(Used))
			{
				Result += Values[Used++];
			}
		}
		return Result;
	}
}
