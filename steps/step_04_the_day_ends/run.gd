extends Node
## The run, once for everybody. Only the host changes it, and the synchronizer sends it to every game.

signal day_over ## Only the host's game acts on it.

const CARD_SECONDS := 3.0 ## How long the card with the day covers the picture.

@export var day_seconds := 120.0 ## How long a day is.

var day := 1
var money := 0
var time_left := 0.0 ## Every game counts it down by itself. Only the host ends the day.
var card_time := 0.0

@onready var day_label: Label = $"../UI/Run/Boxes/Day/Number"
@onready var time_label: Label = $"../UI/Run/Boxes/Time/Number"
@onready var money_label: Label = $"../UI/Run/Boxes/Money/Number"
@onready var card: Control = $"../UI/Card"
@onready var card_title: Label = $"../UI/Card/Box/Title"
@onready var card_line: Label = $"../UI/Card/Box/Line"

## Before a run starts, and when the connection closes.
func reset() -> void:
	day = 1
	money = 0
	time_left = 0.0
	card_time = 0.0

func begin_day(seconds: float) -> void:
	time_left = seconds
	card_time = CARD_SECONDS

func _process(delta: float) -> void:
	money_label.text = "$%d" % money
	day_label.text = str(day)
	time_label.text = "%d:%02d" % [floori(time_left / 60.0), int(time_left) % 60]
	card_time -= delta
	card.visible = card_time > 0.0
	card_title.text = "DAY %d" % day
	card_line.text = "$%d" % money
	if time_left > 0.0:
		time_left = maxf(time_left - delta, 0.0)
		if time_left == 0.0 and multiplayer.is_server():
			day_over.emit()
