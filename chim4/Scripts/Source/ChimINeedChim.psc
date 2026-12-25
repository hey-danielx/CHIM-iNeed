Scriptname ChimINeedChim Hidden
{Runs the chim-ineed Eat Food and Drink Water actions for CHIM. The patched iNeed follower effect eats or drinks and reports the result through _SNChimBridge.}

; Called by chim.dll for the actions in CHIM/Plugins/chim-ineed/assets/actions.json.
Function OnChimAction(String requestId, String asAction, Actor akActor, ObjectReference akTarget, Float value, String argsJson) Global
	If !akActor
		CHIM_API.CompleteRequest(requestId, "failed", "no actor")
		Return
	EndIf
	; The iNeed follower effect knows its follower by the base name.
	String FollowerName = akActor.GetBaseObject().GetName()
	If asAction == "chim_ineed_eat_food"
		akActor.SendModEvent("_SN_ChimEat", FollowerName)
		CHIM_API.CompleteRequest(requestId, "succeeded", FollowerName + " looks for food.")
	ElseIf asAction == "chim_ineed_drink_water"
		akActor.SendModEvent("_SN_ChimDrink", FollowerName)
		CHIM_API.CompleteRequest(requestId, "succeeded", FollowerName + " looks for a drink.")
	Else
		CHIM_API.CompleteRequest(requestId, "skipped", "unknown action")
	EndIf
EndFunction
