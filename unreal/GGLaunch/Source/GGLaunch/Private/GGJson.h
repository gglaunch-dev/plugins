// Small readers for the service's JSON. The envelope is read with FJsonSerializer. Game data is cut out of the
// original text instead: FJsonObject ignores the case of member names, so re-writing it could change it.
#pragma once

#include "CoreMinimal.h"
#include "Dom/JsonObject.h"
#include "Dom/JsonValue.h"
#include "Serialization/JsonReader.h"
#include "Serialization/JsonSerializer.h"

namespace GGJson
{
	inline TSharedPtr<FJsonObject> Parse(const FString& Text)
	{
		TSharedPtr<FJsonObject> Result;
		const TSharedRef<TJsonReader<>> Reader = TJsonReaderFactory<>::Create(Text);
		if (!FJsonSerializer::Deserialize(Reader, Result))
		{
			return nullptr;
		}
		return Result;
	}

	inline FString Str(const TSharedPtr<FJsonObject>& From, const TCHAR* Name)
	{
		FString Result;
		if (From.IsValid())
		{
			From->TryGetStringField(Name, Result);
		}
		return Result;
	}

	inline bool Bool(const TSharedPtr<FJsonObject>& From, const TCHAR* Name)
	{
		bool bResult = false;
		if (From.IsValid())
		{
			From->TryGetBoolField(Name, bResult);
		}
		return bResult;
	}

	/** False when the member is missing or null. */
	inline bool MaybeLong(const TSharedPtr<FJsonObject>& From, const TCHAR* Name, int64& Out)
	{
		Out = 0;
		return From.IsValid() && From->TryGetNumberField(Name, Out);
	}

	inline int64 Long(const TSharedPtr<FJsonObject>& From, const TCHAR* Name)
	{
		int64 Result = 0;
		MaybeLong(From, Name, Result);
		return Result;
	}

	inline TSharedPtr<FJsonObject> Object(const TSharedPtr<FJsonObject>& From, const TCHAR* Name)
	{
		const TSharedPtr<FJsonObject>* Result = nullptr;
		if (From.IsValid() && From->TryGetObjectField(Name, Result))
		{
			return *Result;
		}
		return nullptr;
	}

	inline TArray<TSharedPtr<FJsonObject>> Objects(const TSharedPtr<FJsonObject>& From, const TCHAR* Name)
	{
		TArray<TSharedPtr<FJsonObject>> Result;
		const TArray<TSharedPtr<FJsonValue>>* Values = nullptr;
		if (From.IsValid() && From->TryGetArrayField(Name, Values))
		{
			for (const TSharedPtr<FJsonValue>& Value : *Values)
			{
				const TSharedPtr<FJsonObject>* Item = nullptr;
				if (Value.IsValid() && Value->TryGetObject(Item))
				{
					Result.Add(*Item);
				}
			}
		}
		return Result;
	}

	/** The text of a member of the outermost object, exactly as received; empty when there is no such member. */
	inline FString Raw(const FString& Text, const TCHAR* Name)
	{
		int32 Depth = 0;
		int32 StringStart = INDEX_NONE;
		int32 ValueStart = INDEX_NONE;
		FString LastString;
		bool bInString = false;
		for (int32 Index = 0; Index < Text.Len(); ++Index)
		{
			const TCHAR Char = Text[Index];
			if (bInString)
			{
				if (Char == TEXT('\\'))
				{
					++Index;
				}
				else if (Char == TEXT('"'))
				{
					bInString = false;
					if (Depth == 1 && ValueStart == INDEX_NONE)
					{
						LastString = Text.Mid(StringStart, Index - StringStart);
					}
				}
				continue;
			}
			if (Depth == 1 && ValueStart != INDEX_NONE && (Char == TEXT(',') || Char == TEXT('}')))
			{
				return Text.Mid(ValueStart, Index - ValueStart).TrimStartAndEnd();
			}
			if (Char == TEXT('"'))
			{
				bInString = true;
				StringStart = Index + 1;
			}
			else if (Char == TEXT('{') || Char == TEXT('['))
			{
				++Depth;
			}
			else if (Char == TEXT('}') || Char == TEXT(']'))
			{
				--Depth;
			}
			else if (Char == TEXT(':') && Depth == 1 && ValueStart == INDEX_NONE && LastString.Equals(Name, ESearchCase::CaseSensitive))
			{
				ValueStart = Index + 1;
			}
		}
		return FString();
	}

	/** A string as a JSON string literal, quotes included. */
	inline FString Quote(const FString& Value)
	{
		FString Result = TEXT("\"");
		for (const TCHAR Char : Value)
		{
			if (Char == TEXT('"') || Char == TEXT('\\'))
			{
				Result.AppendChar(TEXT('\\'));
				Result.AppendChar(Char);
			}
			else if (static_cast<uint32>(Char) < 0x20)
			{
				Result += FString::Printf(TEXT("\\u%04x"), static_cast<uint32>(Char));
			}
			else
			{
				Result.AppendChar(Char);
			}
		}
		Result.AppendChar(TEXT('"'));
		return Result;
	}
}
