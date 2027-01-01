// GG Launch for Unreal Engine 5: rooms, quick match, shared game data, dice, cards and turns, kick, ban and ping,
// leaderboards and cloud saves. Docs: https://api.gglaunch.dev/llms-full.txt
// Call everything from the game thread; results and events arrive there too.
#pragma once

#include "CoreMinimal.h"
#include "Containers/Ticker.h"
#include "Subsystems/GameInstanceSubsystem.h"
#include "GGLaunchTypes.h"
#include "GGLaunchSubsystem.generated.h"

class FJsonObject;
class IWebSocket;

DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGDevKeyDone, bool, bSuccess, const FGGDevKey&, DevKey, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGRoomDone, bool, bSuccess, const FGGRoom&, Room, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGJoinDone, bool, bSuccess, const FGGPlayer&, Me, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGScoreDone, bool, bSuccess, const FGGScoreResult&, Result, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGLeaderboardDone, bool, bSuccess, const FGGLeaderboard&, Leaderboard, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_TwoParams(FGGSaveDone, bool, bSuccess, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGLoadDone, bool, bSuccess, const FString&, DataJson, const FGGError&, Error);

DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FGGOnMessage, const FString&, DataJson, const FString&, FromId);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnPlayer, const FGGPlayer&, Player);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FGGOnLeave, const FString&, PlayerId, const FString&, Reason);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnPlayerId, const FString&, PlayerId);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnState, const FString&, StateJson);
DECLARE_DYNAMIC_MULTICAST_DELEGATE(FGGOnSignal);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnError, const FGGError&, Error);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FGGOnClose, int32, CloseCode, const FString&, Reason);

DECLARE_DYNAMIC_DELEGATE_FourParams(FGGMatchDone, bool, bSuccess, bool, bMatched, const FGGPlayer&, Me, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGDataDone, bool, bSuccess, const FGGData&, Data, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_FourParams(FGGDataListDone, bool, bSuccess, const TArray<FGGData>&, Keys, const FString&, Next, const FGGError&, Error);
DECLARE_DYNAMIC_DELEGATE_ThreeParams(FGGPingDone, bool, bSuccess, int32, Milliseconds, const FGGError&, Error);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnRolled, const FGGRoll&, Roll);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FGGOnCards, const FString&, Deck, const TArray<FString>&, Cards);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnDeck, const FGGDeck&, Deck);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnTurn, const FGGTurn&, Turn);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FGGOnOpen, bool, bOpen);

/**
 * One per game instance, one room at a time. Set Key, bind the events, then CreateRoom and JoinRoom.
 * Game data is a JSON string both ways, for example {"x":1}.
 */
UCLASS()
class GGLAUNCH_API UGGLaunchSubsystem : public UGameInstanceSubsystem
{
	GENERATED_BODY()

public:
	virtual void Initialize(FSubsystemCollectionBase& Collection) override;
	virtual void Deinitialize() override;

	/** Your public key (pk_...). Never the secret key. */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "GG Launch")
	FString Key;

	/** Change only to use another server, such as a local one. */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "GG Launch")
	FString BaseUrl = TEXT("https://api.gglaunch.dev");

	/** A message from another player. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnMessage OnMessage;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnPlayer OnJoin;

	/** Reason is "banned" when that is why, else empty. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnLeave OnLeave;

	/** The new host's player id. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnPlayerId OnHost;

	/** The shared state the host set. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnState OnState;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnPlayerId OnAway;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnPlayerId OnBack;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnSignal OnReconnecting;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnSignal OnReconnected;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnError OnError;

	/** The room connection is over for good. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnClose OnClose;

	/** No signup: a new dev project (7 days unless claimed). Call once and keep PublicKey. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void CreateDevKey(const FGGDevKeyDone& OnDone);

	/** MaxPlayers 2 to 8, capped by your plan. A lasting room keeps its code and state when empty. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void CreateRoom(const FGGRoomDone& OnDone, int32 MaxPlayers = 8, bool bLasting = false);

	/** Joins with a nickname (1 to 16 characters). Bind the events before calling. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void JoinRoom(const FString& Code, const FString& Name, const FGGJoinDone& OnDone);

	/** Call only when the player really quits. A dropped connection reconnects by itself. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	void Leave();

	/** Sends JSON to everyone else in the room (not echoed back). At most about 15 times a second. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool Send(const FString& DataJson);

	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool SendTo(const FString& PlayerId, const FString& DataJson);

	/** Host only: replaces the shared state (at most 32 KB). Everyone, you too, gets OnState. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool SetState(const FString& DataJson);

	/** Order "desc" (higher is better) or "asc" (times); fixed by the board's first score. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void SubmitScore(const FString& Board, int64 Score, const FString& Name, const FGGScoreDone& OnDone, const FString& Order = TEXT("desc"));

	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void GetLeaderboard(const FString& Board, const FGGLeaderboardDone& OnDone, int32 Limit = 10);

	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void Save(const FString& Slot, const FString& DataJson, const FGGSaveDone& OnDone);

	/** DataJson is empty when the slot is empty. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void Load(const FString& Slot, const FGGLoadDone& OnDone);

	UFUNCTION(BlueprintPure, Category = "GG Launch")
	FString GetRoomCode() const { return RoomCode; }

	UFUNCTION(BlueprintPure, Category = "GG Launch")
	FGGPlayer GetMe() const { return Me; }

	UFUNCTION(BlueprintPure, Category = "GG Launch")
	TArray<FGGPlayer> GetPlayers() const { return Players; }

	/** Latest shared state set by the host, or empty. */
	UFUNCTION(BlueprintPure, Category = "GG Launch")
	FString GetState() const { return State; }

	/** True from a successful JoinRoom until OnClose or Leave, reconnecting included. */
	UFUNCTION(BlueprintPure, Category = "GG Launch")
	bool IsInRoom() const;

	UFUNCTION(BlueprintPure, Category = "GG Launch")
	bool IsReconnecting() const;

	// Quick match, shared game data, host tools, ping and the fair-play helpers (GGLaunchMore.cpp, GGLaunchPlay.cpp).

	/** Dice the server rolled for someone, you too. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnRolled OnRolled;

	/** Your whole hand in a deck. Only you get it. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnCards OnCards;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnDeck OnDeck;

	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnTurn OnTurn;

	/** Quick match rooms: the host opened or closed the room to new matches. */
	UPROPERTY(BlueprintAssignable, Category = "GG Launch")
	FGGOnOpen OnOpen;

	/** Joins an open room with the same mode and size, or makes one. bMatched: the room already existed. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void QuickMatch(const FString& Name, const FGGMatchDone& OnDone, const FString& Mode = TEXT("default"), int32 MaxPlayers = 8);

	/** Host of a quick match room only: close it to new matches or open it again. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool SetOpen(bool bOpen);

	/** True in a quick match room that takes new matches. */
	UFUNCTION(BlueprintPure, Category = "GG Launch")
	bool IsOpen() const { return bRoomOpen; }

	/** A missing key succeeds with Version 0 and empty DataJson. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void GetData(const FString& DataKey, const FGGDataDone& OnDone);

	/** IfVersion -1: the last write wins. 0: only create. N: only if the version is still N, else version_conflict. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void SetData(const FString& DataKey, const FString& DataJson, const FGGDataDone& OnDone, int64 IfVersion = -1);

	/** Keys without their data. Next is empty on the last page. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void ListData(const FGGDataListDone& OnDone, const FString& Prefix = TEXT(""), int32 Limit = 50);

	/** Host only: removes a player. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool Kick(const FString& TargetId);

	/** Host only: removes a player and keeps them out of this room. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool Ban(const FString& TargetId);

	/** Round trip to the server. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "OnDone"))
	void Ping(const FGGPingDone& OnDone);

	/** The server rolls and everyone gets OnRolled. Sides 2 to 1000, Count 1 to 20. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool Roll(int32 Sides = 6, int32 Count = 1, const FString& Tag = TEXT(""));

	/** Host only. Preset "standard52" or "standard54". Draw "host" or "anyone". */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool CreateDeck(const FString& Deck, const FString& Preset = TEXT("standard52"), const FString& Draw = TEXT("host"));

	/** Host only: a deck of your own cards (each 1 to 24 characters). */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool CreateCustomDeck(const FString& Deck, const TArray<FString>& Cards, const FString& Draw = TEXT("host"));

	/** Host only. To is a player id or "table". */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool Deal(const FString& Deck, const FString& To, int32 Count = 1);

	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool DrawCards(const FString& Deck, int32 Count = 1);

	/** Moves cards you hold to the table, or to another player. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool PlayCards(const FString& Deck, const TArray<FString>& Cards, const FString& To = TEXT("table"));

	/** Host only. bCollect puts every hand and the table back first. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool ShuffleDeck(const FString& Deck, bool bCollect = false);

	/** Asks for your hand and the deck again. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool GetHand(const FString& Deck);

	/** Host only. Empty Order: everyone in join order. Seconds 5 to 600 per turn, 0 for no limit. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch", meta = (AutoCreateRefTerm = "Order"))
	bool StartTurns(const TArray<FString>& Order, int32 Seconds = 0);

	/** The current player or the host. */
	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool EndTurn();

	UFUNCTION(BlueprintCallable, Category = "GG Launch")
	bool StopTurns();

	/** Empty when turns are not running. */
	UFUNCTION(BlueprintPure, Category = "GG Launch")
	FString GetTurnPlayer() const { return TurnPlayer; }

private:
	/** The frames of the helpers above, and what a welcome says about them. */
	void HandlePlayFrame(const FString& Type, const TSharedPtr<FJsonObject>& Frame);
	bool HostOnly(const TCHAR* What, const TCHAR* Code);
	void FailPings();
	void TryMatch();

	UFUNCTION()
	void OnMatchJoined(bool bSuccess, const FGGPlayer& Joined, const FGGError& Error);

	FString TurnPlayer;
	bool bRoomOpen = false;
	/** Pings waiting for their pong: number to callback and send time. */
	TMap<int32, TPair<FGGPingDone, double>> Pings;
	int32 PingNumber = 0;
	FGGMatchDone MatchDone;
	FString MatchName;
	FString MatchMode;
	int32 MatchSize = 0;
	int32 MatchTries = 0;
	bool bMatched = false;
	/** True once the match answered and the join of that room began. */
	bool bMatchJoining = false;

	enum class EPhase : uint8
	{
		Idle,
		Joining,
		Open,
		Waiting,
		Resuming
	};

	/** Success, the parsed reply (null for 204), the reply's text, the error. */
	using FReply = TFunction<void(bool, const TSharedPtr<FJsonObject>&, const FString&, const FGGError&)>;

	void Request(const FString& Verb, const FString& Path, const FString& Body, bool bAsPlayer, FReply Done);
	bool CheckKey(FGGError& OutError) const;
	FGGError MakeError(const FString& Code, const FString& Message, const FString& Hint, const FString& Docs = FString()) const;
	FString Base() const;
	FString PlayerId() const;

	void OpenSocket(const FString& Url, double TimeoutSeconds);
	void DropSocket(int32 CloseCode, const FString& Reason);
	bool Tick(float DeltaTime);
	void HandleFrame(const FString& Text);
	void HandleClosed(int32 CloseCode, const FString& Reason);
	void ScheduleRetry();
	void FailJoin(const FGGError& Error);
	void Finish(int32 CloseCode, const FString& Reason);
	bool SendFrame(const FString& Frame);

	TSharedPtr<IWebSocket> Socket;
	FTSTicker::FDelegateHandle TickHandle;
	FGGJoinDone JoinDone;
	EPhase Phase = EPhase::Idle;
	FString RoomCode;
	FGGPlayer Me;
	TArray<FGGPlayer> Players;
	FString State;
	FString SocketUrl;
	FString ResumeToken;
	TArray<FString> Queue;
	bool bKicked = false;
	int32 Attempt = 0;
	/** Numbers the sockets, so that late events of a dropped one are ignored. */
	int32 SocketSerial = 0;
	/** Numbers the joins, so that a late room lookup of a cancelled one is ignored. */
	int32 JoinSerial = 0;
	double DroppedAt = 0;
	double NextTryAt = 0;
	double Deadline = 0;
};
