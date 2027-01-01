# GG Launch for Unreal Engine 5

**Status: Tested in Unreal Engine 5.9.** Rooms, messages, reconnect, scores and saves were run against the service from C++ in the
editor; not yet run in a packaged or shipped game. If something does not work, fix it here and keep the
frames in `Source/GGLaunch/Private/GGWire.h` as they are: they are checked against the service.

Multiplayer rooms (2 to 8 players), quick match, dice, cards and turns, leaderboards, cloud saves and shared game data, for C++ and Blueprints. A runtime plugin with no third-party code
and no server of your own. Full reference for AI coding agents:
https://api.gglaunch.dev/llms.txt

Platforms: uses only Unreal's own cross-platform modules. Built so far with Unreal Engine 5.9; tell us if your platform fails to build.

## Install

The repository, with every GG Launch kit, engine example and starter (MIT): https://github.com/gglaunch-dev/plugins

1. Copy `unreal/GGLaunch` from the repository into your project's `Plugins/` folder (make `Plugins/` if it is missing).
2. Enable it: Edit, Plugins, "GG Launch" (or add `{"Name": "GGLaunch", "Enabled": true}` to `Plugins` in the `.uproject`), and restart
   the editor. It is built from source, so the computer needs Xcode or Visual Studio. In a Blueprint-only project, if the editor
   cannot build it, add any C++ class (Tools, New C++ Class) and build once.
3. To use it from C++, add `"GGLaunch"` to the dependency modules in your game's `.Build.cs`.

A public key: `curl -X POST https://api.gglaunch.dev/api/v1/projects/dev` (no signup). Put `publicKey` in the game, open `claimUrl`
within 7 days to keep the project, and never ship `secretKey`.

## C++ example

Save as `GGHello.h` in your game module, place the actor in a level, set Public Key, and run two copies; give the second one the
room code the first one logs.

```cpp
#pragma once
#include "Engine/GameInstance.h"
#include "GameFramework/Actor.h"
#include "GGLaunchSubsystem.h"
#include "GGHello.generated.h"
UCLASS()
class AGGHello : public AActor
{
	GENERATED_BODY()
	UPROPERTY(EditAnywhere, Category = "GG") FString PublicKey;
	UPROPERTY(EditAnywhere, Category = "GG") FString Code; // leave empty in the first copy
	UGGLaunchSubsystem* GG() const { return GetGameInstance()->GetSubsystem<UGGLaunchSubsystem>(); }
	virtual void BeginPlay() override
	{
		Super::BeginPlay();
		GG()->Key = PublicKey;
		GG()->OnMessage.AddDynamic(this, &AGGHello::Got);
		FGGRoomDone Made; Made.BindDynamic(this, &AGGHello::Created);
		if (Code.IsEmpty()) GG()->CreateRoom(Made, 4); else Join(Code);
	}
	void Join(const FString& Room) { FGGJoinDone Done; Done.BindDynamic(this, &AGGHello::Ready); GG()->JoinRoom(Room, TEXT("Alice"), Done); }
	UFUNCTION() void Created(bool bOk, const FGGRoom& Room, const FGGError& Error) { if (bOk) Join(Room.Code); else Log(Error.Hint); }
	UFUNCTION() void Ready(bool bOk, const FGGPlayer& Me, const FGGError& Error) { Log(bOk ? GG()->GetRoomCode() : Error.Hint); GG()->Send(TEXT("{\"hello\":true}")); }
	UFUNCTION() void Got(const FString& DataJson, const FString& FromId) { Log(FromId + TEXT(" sent ") + DataJson); }
	void Log(const FString& Text) { UE_LOG(LogTemp, Display, TEXT("GG: %s"), *Text); }
};
```

## Blueprint steps

1. In a Blueprint (for example the level Blueprint), from Event BeginPlay add the node "Get GGLaunchSubsystem".
2. From it, "Set Key" to your public key.
3. From it, "Bind Event to On Message" (and On Join, On Leave, On Error, On Close as needed).
4. Call "Create Room": drag from its On Done pin and choose "Create Event" or "Add Custom Event". On success, call "Join Room" with
   `Room Code` and a nickname (a friend only needs "Join Room" with the code).
5. After Join Room succeeds, call "Send" with a JSON string such as `{"x":1}`. On Message gives you the JSON and the sender's id;
   read it with Unreal's JSON nodes or your own parsing.

## API

All on `UGGLaunchSubsystem` (`GetGameInstance()->GetSubsystem<UGGLaunchSubsystem>()`), one room at a time.

- `Key`, `BaseUrl` (default `https://api.gglaunch.dev`).
- `CreateDevKey`, `CreateRoom(OnDone, MaxPlayers, bLasting)`, `JoinRoom(Code, Name, OnDone)`, `Leave`.
- `Send(DataJson)`, `SendTo(PlayerId, DataJson)`, `SetState(DataJson)` (host only). Each returns false and fires `OnError` when it
  cannot send.
- `SubmitScore(Board, Score, Name, OnDone, Order)`, `GetLeaderboard(Board, OnDone, Limit)`, `Save(Slot, DataJson, OnDone)`,
  `Load(Slot, OnDone)` (DataJson is empty when the slot is empty).
- `GetRoomCode`, `GetMe`, `GetPlayers`, `GetState`, `IsInRoom`, `IsReconnecting`.
- Quick match (no code): `QuickMatch(Name, OnDone, Mode, MaxPlayers)`; OnDone says whether the room already existed. The host may
  `SetOpen(false)` when the game starts; `IsOpen` and `OnOpen` follow it.
- Shared game data every player reads: `GetData(DataKey, OnDone)` (a missing key succeeds with Version 0),
  `SetData(DataKey, DataJson, OnDone, IfVersion)`, `ListData(OnDone, Prefix, Limit)`. Any player can write an unlocked key, so check it.
- Host: `Kick(PlayerId)`, `Ban(PlayerId)` (they cannot rejoin the room). Anyone: `Ping(OnDone)` gives the round trip in milliseconds.
- Dice, cards and turns, decided by the server: `Roll(Sides, Count, Tag)`; `CreateDeck`, `CreateCustomDeck`, `Deal`, `DrawCards`,
  `PlayCards`, `ShuffleDeck`, `GetHand`; `StartTurns(Order, Seconds)`, `EndTurn`, `StopTurns`, `GetTurnPlayer`. Events: `OnRolled`,
  `OnCards` (your hand only), `OnDeck`, `OnTurn`. A refused request arrives as `OnError` (for example `not_your_turn`).
- Events: `OnMessage`, `OnJoin`, `OnLeave`, `OnHost`, `OnState`, `OnAway`, `OnBack`, `OnReconnecting`, `OnReconnected`, `OnError`,
  `OnClose`.

Game data is a JSON string both ways. Every `OnDone` gives a success flag and an `FGGError` with `Code`, `Message`, `Hint` and
`Docs`. Read the hint. Call everything from the game thread; results and events arrive there. In C++, the functions you bind must be
`UFUNCTION()`. The subsystem outlives levels: unbind or call `Leave` when your game is done with a room.

## Reconnect

A dropped connection keeps the seat for 30 seconds. The plugin retries by itself (`OnReconnecting`, then `OnReconnected`, same id and
name) and keeps the newest 50 sends made meanwhile. If it cannot, `OnError` gives `resume_failed`, then `OnClose`: join again. Other
players appear with `bAway` set until they return; do not count on them. Call `Leave` only when the player really quits.

Player sign-in (Google, Discord) is not available in this kit yet; only the JavaScript SDK has it.

## Limits

- 2 to 8 players per room (4 on an unclaimed dev project). Nicknames 1 to 16 characters.
- A message's data at most 8 KB, shared state 32 KB, any frame 16 KB. 30 messages a second (bursts of 60); send positions at most
  about 15 times a second.
- Saves: 32 KB (8 KB on a dev project), 3 slots per player. Board and slot names: 1 to 32 characters from `a-z 0-9 _ -`.
- Scores come from the game with the public key, so they can be faked. Do not use them for prizes.
- The anonymous player id is kept in the project's `Saved/GGLaunch/pid.txt`, so two copies of one project on one computer share
  scores and saves.

Left out (the protocol has it, see section 4 of https://api.gglaunch.dev/llms-full.txt): fast mode. Also not here yet: automatic
error reports.
