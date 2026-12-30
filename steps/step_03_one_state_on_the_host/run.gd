extends Node
## The run, once for everybody. Only the host changes it, and the synchronizer sends it to every game.

var money := 0

@onready var money_label: Label = $"../UI/Run/Boxes/Money/Number"

## Before a run starts, and when the connection closes.
func reset() -> void:
	money = 0

func _process(_delta: float) -> void:
	money_label.text = "$%d" % money
