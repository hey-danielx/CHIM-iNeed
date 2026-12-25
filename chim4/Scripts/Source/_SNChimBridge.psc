Scriptname _SNChimBridge
{NPC only bridge for CHIM (plugin chim-ineed). Same functions as the CHIM (Legacy) bridge, which this replaces. Player hunger is left to the human.}

; True when CHIM is loaded and the chim-ineed plugin is enabled. The SKSE check comes first, so CHIM_API is never called without CHIM.
Bool Function IsCHIMLoaded() Global
	If SKSE.GetPluginVersion("CHIM") <= 0 || CHIM_API.GetApiVersion() < 1
		Return False
	EndIf
	Return CHIM_API.IsPluginEnabled("chim-ineed", "")
EndFunction

String Function JsonBool(Bool abValue) Global
	If abValue
		Return "true"
	EndIf
	Return "false"
EndFunction

; Returns asText as the inside of a JSON string: backslashes and double quotes get a backslash. Actor names and
; result lines come from the game and other mods, so they may hold either. Text without them is returned as is.
String Function JsonEscape(String asText) Global
	If StringUtil.Find(asText, "\"") < 0 && StringUtil.Find(asText, "\\") < 0
		Return asText
	EndIf
	String Escaped = ""
	Int Start = 0
	Int TextLength = StringUtil.GetLength(asText)
	While Start < TextLength
		Int Next = StringUtil.Find(asText, "\"", Start)
		Int Slash = StringUtil.Find(asText, "\\", Start)
		If Next < 0 || (Slash >= 0 && Slash < Next)
			Next = Slash
		EndIf
		If Next < 0
			Return Escaped + StringUtil.Substring(asText, Start)
		EndIf
		; Substring with a length of 0 returns the rest, so an empty piece is skipped.
		If Next > Start
			Escaped += StringUtil.Substring(asText, Start, Next - Start)
		EndIf
		Escaped += "\\" + StringUtil.GetNthChar(asText, Next)
		Start = Next + 1
	EndWhile
	Return Escaped
EndFunction

; Sends one chim-ineed event. akFollower may be None: CHIM leaves it out and the server finds the follower by name.
Function SendEvent(String asType, Actor akFollower, String asName, String asText, String asFields) Global
	Actor[] Actors = New Actor[1]
	Actors[0] = akFollower
	String[] Roles = New String[1]
	Roles[0] = "follower"
	CHIM_API.SendContextEvent("plugin.chim-ineed." + asType, Actors, Roles, "{\"text\":\"" + JsonEscape(asText) + "\",\"actor_name\":\"" + JsonEscape(asName) + "\"" + asFields + "}")
EndFunction

Function SetNeedMarker(_SNQuestScript akQuest, Actor akFollower, String asName, String asNeed, Bool abNoSupplies) Global
	If !akQuest || !akFollower || asName == ""
		Return
	EndIf
	If !akQuest.AreFollowerNeedsEnabled()
		Return
	EndIf

	akQuest.SendModEvent("_SN_FollowerNeedMarker", asName + "|" + asNeed)
	If !IsCHIMLoaded()
		Return
	EndIf

	String Need = _SNNeedsAPI.DescribeFollowerNeed(asNeed, abNoSupplies)
	SendEvent("need_changed", akFollower, asName, asName + " is " + Need + ".", ",\"need\":\"" + asNeed + "\",\"no_supplies\":" + JsonBool(abNoSupplies) + ",\"cleared\":false")
	; Nearby NPCs see it too. Timed, so a load drops it; the follower effect sets it again while the need lasts.
	CHIM_API.SetActorState(akFollower, "chim-ineed." + asNeed, "Is " + Need + ".", 3600)
EndFunction

Function ClearNeedMarker(_SNQuestScript akQuest, String asName, String asNeed) Global
	If !akQuest || asName == "" || asNeed == ""
		Return
	EndIf

	akQuest.SendModEvent("_SN_FollowerNeedCleared", asName + "|" + asNeed)
	If !IsCHIMLoaded()
		Return
	EndIf

	; The patched iNeed scripts pass only the name here. The server finds the follower by name when this is None.
	Actor Follower = CHIM_API.FindNearbyActor(asName, 4096.0)
	String StateLine
	If asNeed == "thirsty"
		StateLine = asName + " is no longer thirsty."
	Else
		StateLine = asName + " is no longer hungry."
	EndIf
	SendEvent("need_changed", Follower, asName, StateLine, ",\"need\":\"" + asNeed + "\",\"no_supplies\":false,\"cleared\":true")
	; A follower who ate away from the player is not found, so the fact is cleared from every actor instead. Followers
	; who still have that need set it again on their next update (about every 15 game minutes).
	If Follower
		CHIM_API.ClearActorState(Follower, "chim-ineed." + asNeed)
	Else
		CHIM_API.ClearActorStateForAll("chim-ineed." + asNeed)
	EndIf
EndFunction

; Kept from the CHIM (Legacy) bridge for other callers. The chim-ineed server half now writes these prompts.
String Function NeedCommentPrompt(String asNeed, Bool abNoSupplies, Bool abBored) Global
	String Prefix = ""
	If abBored
		Prefix = "You have a quiet moment. "
	EndIf
	If asNeed == "thirsty"
		If abNoSupplies
			Return Prefix + "You are thirsty and have nothing to drink. Make one short in-character comment about needing water. Do not mention mods, meters, or game menus."
		EndIf
		Return Prefix + "You are thirsty. Make one short in-character comment about needing a drink. Do not mention mods, meters, or game menus."
	EndIf
	If abNoSupplies
		Return Prefix + "You are hungry and have no food. Make one short in-character comment about needing a meal. Do not mention mods, meters, or game menus."
	EndIf
	Return Prefix + "You are hungry. Make one short in-character comment about needing food. Do not mention mods, meters, or game menus."
EndFunction

; Asks CHIM for one short comment about the need. The chim-ineed server half writes the prompt.
Function RequestNeedComment(Actor akFollower, String asNeed, Bool abNoSupplies, Bool abBored) Global
	CHIM_API.RequestTurn(akFollower, "plugin.chim-ineed.need_changed", "{\"need\":\"" + asNeed + "\",\"no_supplies\":" + JsonBool(abNoSupplies) + ",\"bored\":" + JsonBool(abBored) + "}", False)
EndFunction

Function TriggerNeedComment(_SNQuestScript akQuest, Actor akFollower, String asName, String asNeed, Bool abNoSupplies) Global
	If !akQuest || !akFollower || asName == ""
		Return
	EndIf
	If !akQuest.AreFollowerNeedsEnabled()
		Return
	EndIf
	If !akQuest.ChimNeedCommentReady(asName, asNeed)
		Return
	EndIf

	akQuest.ChimMarkNeedComment(asName, asNeed)
	akQuest.SendModEvent("_SN_FollowerNeed", asName + "|" + asNeed)
	If !IsCHIMLoaded()
		Return
	EndIf

	RequestNeedComment(akFollower, asNeed, abNoSupplies, False)
EndFunction

Function TriggerNeedBoredComment(_SNQuestScript akQuest, Actor akFollower, String asName, String asNeed, Bool abNoSupplies) Global
	If !akQuest || !akFollower || asName == ""
		Return
	EndIf
	If !akQuest.AreFollowerNeedsEnabled() || !IsCHIMLoaded()
		Return
	EndIf
	; Called on every follower update while the need lasts, so this keeps the timed state alive, also after a load.
	String Need = _SNNeedsAPI.DescribeFollowerNeed(asNeed, abNoSupplies)
	CHIM_API.SetActorState(akFollower, "chim-ineed." + asNeed, "Is " + Need + ".", 3600)
	If !akQuest.ChimBoredRepeatReady(asName, asNeed)
		Return
	EndIf

	; The game skips the turn while the player talks or another line plays.
	akQuest.ChimMarkBoredRepeat(asName, asNeed)
	; Marks the need again, as the CHIM (Legacy) bridge did, so a need the server missed (the plugin was off or the
	; NPC was not registered yet when it started) still reaches the follower's prompt.
	SendEvent("need_changed", akFollower, asName, asName + " is " + Need + ".", ",\"need\":\"" + asNeed + "\",\"no_supplies\":" + JsonBool(abNoSupplies) + ",\"cleared\":false")
	RequestNeedComment(akFollower, asNeed, abNoSupplies, True)
EndFunction

Function NotifyFollowerNeed(_SNQuestScript akQuest, Actor akFollower, String asName, String asNeed, Bool abNoSupplies) Global
	SetNeedMarker(akQuest, akFollower, asName, asNeed, abNoSupplies)
	TriggerNeedComment(akQuest, akFollower, asName, asNeed, abNoSupplies)
EndFunction

; The Eat Food and Drink Water results, as a need_action event the follower and nearby NPCs see.
Function ReportCommandResult(String asNpcName, String asCommand, String asParameter, String asResult) Global
	If asNpcName == "" || !IsCHIMLoaded()
		Return
	EndIf
	String Need = "hungry"
	If asCommand == "ExtCmdINeed_Drink"
		Need = "thirsty"
	EndIf
	SendEvent("need_action", CHIM_API.FindNearbyActor(asNpcName, 4096.0), asNpcName, asResult, ",\"need\":\"" + Need + "\"")
EndFunction
