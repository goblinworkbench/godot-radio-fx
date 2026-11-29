# SPDX-License-Identifier: MIT
extends Node
## Minimal independent scene for two simultaneous channels; no game dependencies.

func _ready() -> void:
	$Orderwire.set_parameters({"mode": "ORDERWIRE", "signal_mode": "ORDERWIRE", "link_quality": 35.0})
