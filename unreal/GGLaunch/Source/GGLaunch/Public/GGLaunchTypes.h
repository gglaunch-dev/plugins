#pragma once

#include "CoreMinimal.h"
#include "GGLaunchTypes.generated.h"

/** Every failure: a stable Code, a readable Message and a Hint that says what to do. */
USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGError
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Code;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Message;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Hint;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Docs;
};

USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGPlayer
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Id;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Name;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	bool bHost = false;

	/** Their connection dropped; they keep the seat for up to 30 s. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	bool bAway = false;

	/** Only on your own player: the id your leaderboard entry shows. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Ref;
};

USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGDevKey
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString ProjectId;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString PublicKey;

	/** For your server or terminal only. Never put it in a game, a build or a repository. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString SecretKey;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString ClaimUrl;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString ExpiresAt;
};

USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGRoom
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Code;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString InviteUrl;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int32 MaxPlayers = 0;
};

USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGScoreResult
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Board;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Order;

	/** False when the board is full and the score did not make it; Rank and Best are then 0. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	bool bRanked = false;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Rank = 0;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Best = 0;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	bool bImproved = false;
};

USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGEntry
{
	GENERATED_BODY()

	/** Empty on FGGLeaderboard::Me. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Id;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Rank = 0;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Name;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Score = 0;

	/** ISO time; empty on FGGLeaderboard::Me. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString At;
};

USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGLeaderboard
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Board;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Order;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Total = 0;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	TArray<FGGEntry> Entries;

	/** False when this player has no score on the board. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	bool bHasMe = false;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FGGEntry Me;
};

/** One shared game data entry. Anything written with the public key comes from players: check it. */
USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGData
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Key;

	/** The JSON text. Empty when the key does not exist, and in ListData. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString DataJson;

	/** 0 when the key does not exist. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Version = 0;

	/** Written with the secret key: players cannot change it. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	bool bLocked = false;

	/** Set by ListData and SetData. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Bytes = 0;
};

/** Dice the server rolled. */
USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGRoll
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString From;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int32 Sides = 0;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	TArray<int32> Results;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Tag;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 Seq = 0;
};

/** What everyone knows about a deck. */
USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGDeck
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Deck;

	/** Cards not dealt yet. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int32 Left = 0;

	/** Player id to the number of cards they hold. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	TMap<FString, int32> Hands;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	TArray<FString> Table;
};

USTRUCT(BlueprintType)
struct GGLAUNCH_API FGGTurn
{
	GENERATED_BODY()

	/** Whose turn it is; empty when turns stopped. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Player;

	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int32 N = 0;

	/** Milliseconds since 1970; 0 without a time limit. */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	int64 EndsAt = 0;

	/** "start", "end", "timeout" or "left". */
	UPROPERTY(BlueprintReadOnly, Category = "GG Launch")
	FString Reason;
};
