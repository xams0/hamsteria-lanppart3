extends Node

## Hamsteria Demo - Speedrun Timer
##
## Mode solo (aucun serveur configuré ou joignable) :
##   le chrono démarre au bouton Start (signal game_start_sig), se met en pause avec le jeu
##   et s'arrête quand la voiture entre dans l'OVNI final.
##
## Mode course (serveur configuré dans user://speedrun_race.cfg) :
##   après Start, le hamster est gelé jusqu'au départ lancé par l'admin. Compte à rebours
##   de 5 s synchronisé sur l'horloge du serveur, puis chrono commun à tous les joueurs,
##   temps limite optionnel (compte à rebours), temps de passage envoyés au serveur.
##   L'admin peut mettre en PAUSE (hamsters gelés, chrono figé, reprise avec compte à rebours)
##   ou STOP (course terminée ; « Nouvelle course » remet le chrono à zéro).
##
## Dans les deux modes, les temps de passage aux checkpoints sont affichés.
## F8 : afficher / masquer le chrono.

const LOG_NAME := "Maxime-SpeedrunTimer"
const CONFIG_PATH := "user://speedrun_race.cfg"
const DEFAULT_PORT := 24680
const UFO_TAKEOFF_SCRIPT := "res://ufo_takeoff.gd"
const CHECKPOINT_SCRIPT := "res://checkpoint.gd"
const CHECKPOINT_SELECT_SCRIPT := "res://checkpoint_select.gd"
const START_MENU_SCRIPT := "res://start_game.gd"
const COUNTDOWN_SCRIPT := "res://count_down.gd"
const CHECKPOINT_MENU_METHOD := "_on_check_point_menu_pressed"
const GO_DISPLAY_MS := 1500.0
# Dernier checkpoint du parcours : le flipper qui propulse vers l'OVNI (cible de F1 pour l'admin).
const LAST_CHECKPOINT := "EndingFlipperCheckpoint"

# Non typés : scripts du mod chargés dynamiquement (hud.gd, race_client.gd)
var _hud
var _client
var _player_id := ""
var _player_name := ""

# Scène du niveau et noeuds du jeu utilisés
var _scene: Node = null
var _wheeler: Node = null
var _start_menu: CanvasItem = null
var _checkpoints: Array[Node] = []
var _checkpoint_menu_buttons: Array[BaseButton] = []
var _number_sound: Node = null
var _go_sound: Node = null

# Partie en cours
var _in_game := false
var _start_menu_hidden_since_start := false
var _checkpoint_states := {}  # checkpoint -> already_triggered
var _splits: Array = []  # { "name": String, "ms": float }
var _finish_ms := -1.0

# Mode solo
var _solo_elapsed_ms := 0.0
var _solo_running := false

# Mode course
var _race_known := false
var _race_id := -1
var _race_phase := "lobby"  # lobby | running | paused | finished
var _race_start_at := 0.0  # horloge serveur (ms), décalé par le serveur pour exclure les pauses
var _race_release_at := 0.0  # instant où les hamsters sont libérés (départ ou reprise après pause)
var _race_frozen_elapsed := 0.0  # temps figé en pause / à la fin
var _race_end_reason := ""  # "time" | "stop" | "all_finished"
var _race_duration_ms := 0.0  # 0 = pas de limite
var _finish_banner_until := 0.0  # horloge locale (ms)
var _raced_this_race := false
var _restarted_after_finish := false  # arrivé puis relancé Start : hamster gelé, pas de 2e tentative
var _is_admin := false  # désigné par le serveur (joueur sur le PC du serveur) : outils de test
# Ordre officiel du parcours, lu dans le menu « Checkpoints » du jeu : [{ "id", "label" }]
var _course: Array = []
var _course_index := {}  # id -> rang (1..n)
# Contrôles du serveur (compétition) : CP franchis dans le désordre, disqualification à l'arrivée
var _order_warning := ""
var _dsq := false
var _dsq_missing: Array = []
var _timed_out := false
var _locked := false
var _last_countdown_number := -1
var _sent_status := ""


func _init() -> void:
	ModLoaderLog.info("Init", LOG_NAME)
	_deactivate_for_next_launch()


## v1.2 : le mod n'est actif que si le jeu a été lancé par Hamsteria Lanppart3.exe.
## Le lanceur active override.cfg (copie de override.lanppart.cfg) juste avant de lancer le jeu ;
## Godot ne le lit qu'au démarrage : on le retire tout de suite, et un lancement suivant depuis
## Steam donne le jeu original. Seul un override.cfg qui charge le Mod Loader est supprimé.
func _deactivate_for_next_launch() -> void:
	var path := OS.get_executable_path().get_base_dir().path_join("override.cfg")
	if not FileAccess.file_exists(path):
		return
	if not FileAccess.get_file_as_string(path).contains("ModLoader"):
		ModLoaderLog.info("override.cfg étranger au mod : conservé", LOG_NAME)
		return
	var err := DirAccess.remove_absolute(path)
	if err == OK:
		ModLoaderLog.info("Mod désactivé pour le prochain lancement (override.cfg retiré)", LOG_NAME)
	else:
		ModLoaderLog.warning("Impossible de retirer override.cfg (erreur %d)" % err, LOG_NAME)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dir: String = get_script().resource_path.get_base_dir()

	_hud = load(dir.path_join("hud.gd")).new()
	add_child(_hud)

	_client = load(dir.path_join("race_client.gd")).new()
	add_child(_client)
	_client.connected.connect(_on_server_connected)
	_client.disconnected.connect(_on_server_disconnected)
	_client.message_received.connect(_on_server_message)

	_load_config()


# ---------------------------------------------------------------- Configuration

func _load_config() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CONFIG_PATH)

	var address: String = str(cfg.get_value("race", "server", "")).strip_edges()
	_player_name = str(cfg.get_value("race", "name", "")).strip_edges()
	_player_id = str(cfg.get_value("race", "id", ""))

	if _player_id.is_empty():
		_player_id = "%x%x" % [randi(), randi()]
		cfg.set_value("race", "id", _player_id)
	if not cfg.has_section_key("race", "server"):
		cfg.set_value("race", "server", "")
		cfg.set_value("race", "name", "")
	cfg.save(CONFIG_PATH)

	if _player_name.is_empty():
		_player_name = _steam_name()
	if _player_name.is_empty():
		_player_name = OS.get_environment("USERNAME")

	if address.is_empty():
		ModLoaderLog.info("Aucun serveur configuré : mode solo", LOG_NAME)
		return

	var port := DEFAULT_PORT
	var colon := address.rfind(":")
	if colon > 0:
		port = int(address.substr(colon + 1))
		address = address.substr(0, colon)
	_client.host = address
	_client.port = port
	ModLoaderLog.info("Serveur de course : %s:%d (joueur \"%s\")" % [address, port, _player_name], LOG_NAME)


func _steam_name() -> String:
	if not Engine.has_singleton("Steam"):
		return ""
	var steam := Engine.get_singleton("Steam")
	if steam.has_method("getPersonaName"):
		return str(steam.call("getPersonaName"))
	return ""


# ---------------------------------------------------------------- Boucle principale

func _process(delta: float) -> void:
	_try_hook_scene()
	_update_menu_state()

	if _is_race_mode():
		_update_race()
	else:
		_update_solo(delta)

	_poll_checkpoints()
	_update_checkpoint_menu()
	_report_status()


func _physics_process(_delta: float) -> void:
	# Réappliqué à chaque frame : un respawn ou un reset du jeu ne doit pas libérer le hamster.
	if _locked:
		_set_bodies_frozen(true)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_F8:
			_hud.toggle_panel()
		KEY_F1:
			if _is_admin and _in_game:
				_teleport_before_finish()


# Outil de test admin : téléporte au dernier checkpoint, juste avant l'OVNI.
# Le checkpoint compte comme passé (temps de passage envoyé) : à n'utiliser qu'en test.
func _teleport_before_finish() -> void:
	if _scene == null or not _scene.has_method("respawn"):
		return
	var target := LAST_CHECKPOINT
	if not _checkpoints.any(func(c): return c.name == target):
		if _checkpoints.is_empty():
			return
		target = _checkpoints[-1].name
	ModLoaderLog.info("F1 admin : téléportation à %s" % target, LOG_NAME)
	_scene.call("respawn", target)


func _is_race_mode() -> bool:
	return _race_known and _client.clock_synced


func _elapsed_ms() -> float:
	if _finish_ms >= 0.0:
		return _finish_ms
	if not _is_race_mode():
		return _solo_elapsed_ms
	return _race_elapsed(_client.server_now_ms())


# Même calcul que le serveur : figé en pause / à la fin, sinon depuis le départ (pauses exclues).
func _race_elapsed(now: float) -> float:
	var elapsed := 0.0
	match _race_phase:
		"paused", "finished":
			elapsed = _race_frozen_elapsed
		"running":
			elapsed = (_race_release_at if now < _race_release_at else now) - _race_start_at
	elapsed = maxf(elapsed, 0.0)
	if _race_duration_ms > 0.0:
		elapsed = minf(elapsed, _race_duration_ms)
	return elapsed


func _is_timer_running() -> bool:
	if _finish_ms >= 0.0 or not _in_game:
		return false
	if not _is_race_mode():
		return _solo_running
	return _race_phase == "running" and not _timed_out and _client.server_now_ms() >= _race_release_at


# ---------------------------------------------------------------- Branchement sur le jeu

# La scène du niveau est chargée par l'écran de chargement : on s'y branche dès qu'elle apparaît.
func _try_hook_scene() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene == _scene:
		return
	# L'écran de chargement déclare aussi game_start_sig : on ne veut que la scène du niveau (root_scene.gd).
	if not scene.has_signal("game_start_sig") or not scene.has_method("main_menu_reset"):
		return

	_scene = scene
	_wheeler = scene.get_node_or_null("DemoLevel/Wheeler")
	scene.connect("game_start_sig", _on_game_start)

	var finish_triggers := 0
	_checkpoints.clear()
	for node in scene.find_children("*", "", true, false):
		match _script_path(node):
			UFO_TAKEOFF_SCRIPT:
				node.connect("body_entered", _on_ufo_body_entered)
				finish_triggers += 1
			CHECKPOINT_SCRIPT:
				_checkpoints.append(node)
			START_MENU_SCRIPT:
				_start_menu = node
			COUNTDOWN_SCRIPT:
				_number_sound = node.get_node_or_null("NumberSound")
				_go_sound = node.get_node_or_null("GoSound")
			CHECKPOINT_SELECT_SCRIPT:
				_read_course(node)

	_checkpoint_menu_buttons.clear()
	for button in scene.find_children("*", "BaseButton", true, false):
		for connection in button.pressed.get_connections():
			if connection.callable.get_method() == CHECKPOINT_MENU_METHOD:
				_checkpoint_menu_buttons.append(button)

	ModLoaderLog.info(
		"Branché sur la scène %s (%d checkpoints, parcours de %d CP, %d déclencheur(s) de fin, hamster %s)"
		% [scene.name, _checkpoints.size(), _course.size(), finish_triggers, "trouvé" if _wheeler else "INTROUVABLE"],
		LOG_NAME
	)


# Les boutons du menu « Checkpoints » sont rangés dans l'ordre du parcours ; leur nom est celui du
# checkpoint sans le suffixe « Checkpoint », leur texte est le nom affiché (« Launcher #1 »…).
func _read_course(menu: Node) -> void:
	var grid: Node = menu.get("grid_container")
	if grid == null:
		return
	_course.clear()
	_course_index.clear()
	for button in grid.get_children():
		var id := String(button.name) + "Checkpoint"
		# Certains boutons ont un retour à la ligne dans leur texte (« First Jump\n ») : on le retire.
		var label: String = str(button.get("text")).replace("\n", " ").strip_edges() if button.get("text") != null else ""
		_course.append({"id": id, "label": label if not label.is_empty() else _pretty_checkpoint_name(id)})
		_course_index[id] = _course.size()


static func _script_path(node: Node) -> String:
	var script: Script = node.get_script()
	return script.resource_path if script else ""


func _on_game_start() -> void:
	_in_game = true
	_start_menu_hidden_since_start = false
	if _is_race_mode():
		# En course, les résultats appartiennent à la course (effacés seulement à « Nouvelle course ») :
		# relancer Start ne remet ni le chrono ni l'arrivée à zéro.
		_snapshot_checkpoints()
		if _finish_ms >= 0.0:
			_restarted_after_finish = true
			ModLoaderLog.info("Déjà arrivé : pas de nouvelle tentative pendant cette course", LOG_NAME)
	else:
		_reset_run()
		_solo_running = true
	ModLoaderLog.info("Partie lancée", LOG_NAME)


func _reset_run() -> void:
	_splits.clear()
	_refresh_splits()
	_order_warning = ""
	_dsq = false
	_dsq_missing.clear()
	_hud.set_warning("")
	_finish_ms = -1.0
	_solo_elapsed_ms = 0.0
	_timed_out = false
	_restarted_after_finish = false
	_snapshot_checkpoints()


func _snapshot_checkpoints() -> void:
	_checkpoint_states.clear()
	for checkpoint in _checkpoints:
		_checkpoint_states[checkpoint] = bool(checkpoint.get("already_triggered"))


# Retour au menu principal : le menu Start redevient visible.
func _update_menu_state() -> void:
	if not _in_game or _start_menu == null:
		return
	var menu_visible := _start_menu.is_visible_in_tree()
	if not menu_visible:
		_start_menu_hidden_since_start = true
	elif _start_menu_hidden_since_start:
		_in_game = false
		_solo_running = false
		_set_locked(false)


func _on_ufo_body_entered(body: Node3D) -> void:
	if not _is_timer_running() or body.name != "CarBody":
		return
	_finish_ms = _elapsed_ms() if _is_race_mode() else _solo_elapsed_ms
	_finish_banner_until = _client.local_ms() + 4000.0
	_solo_running = false
	_client.send({"t": "finish", "race": _race_id, "ms": _finish_ms})
	ModLoaderLog.info("Arrivée : %s" % _hud.format_time(_finish_ms), LOG_NAME)


func _poll_checkpoints() -> void:
	for checkpoint in _checkpoints:
		if not is_instance_valid(checkpoint):
			continue
		var triggered := bool(checkpoint.get("already_triggered"))
		var was_triggered: bool = _checkpoint_states.get(checkpoint, triggered)
		_checkpoint_states[checkpoint] = triggered
		if triggered and not was_triggered and _is_timer_running():
			_add_split(checkpoint.name)


func _add_split(checkpoint_name: String) -> void:
	for split in _splits:
		if split.id == checkpoint_name:
			return
	var ms := _elapsed_ms()
	_splits.append(_make_split(checkpoint_name, ms))
	_refresh_splits()
	_client.send({"t": "split", "race": _race_id, "cp": checkpoint_name, "n": _splits.size(), "ms": ms})
	ModLoaderLog.info("Checkpoint %s : %s" % [checkpoint_name, _hud.format_time(ms)], LOG_NAME)


func _make_split(checkpoint_name: String, ms: float) -> Dictionary:
	var idx: int = _course_index.get(checkpoint_name, 0)
	var label: String = _course[idx - 1].label if idx > 0 else _pretty_checkpoint_name(checkpoint_name)
	return {"id": checkpoint_name, "name": label, "idx": idx, "ms": ms}


func _refresh_splits() -> void:
	_hud.set_splits(_splits, _course.size())


# "FirstJumpCheckpoint" -> "First Jump"
static func _pretty_checkpoint_name(checkpoint_name: String) -> String:
	var base := checkpoint_name.trim_suffix("Checkpoint")
	var pretty := ""
	for i in base.length():
		var c := base[i]
		if i > 0 and c == c.to_upper() and c != c.to_lower():
			pretty += " "
		pretty += c
	return pretty if not pretty.is_empty() else checkpoint_name


# En course, la téléportation aux checkpoints (menu pause) est désactivée.
func _update_checkpoint_menu() -> void:
	var disable := _is_race_mode()
	for button in _checkpoint_menu_buttons:
		if is_instance_valid(button) and button.disabled != disable:
			button.disabled = disable


# ---------------------------------------------------------------- Gel du hamster

func _set_locked(locked: bool) -> void:
	if locked == _locked:
		return
	_locked = locked
	_set_bodies_frozen(locked)


func _set_bodies_frozen(frozen: bool) -> void:
	if _wheeler == null or not is_instance_valid(_wheeler):
		return
	for body in _wheeler.find_children("*", "RigidBody3D", true, false):
		var rigid_body := body as RigidBody3D
		if rigid_body.freeze != frozen:
			rigid_body.freeze = frozen
			if not frozen:
				rigid_body.sleeping = false


# ---------------------------------------------------------------- Mode solo

func _update_solo(delta: float) -> void:
	_set_locked(false)
	if _solo_running and _finish_ms < 0.0 and not get_tree().paused:
		_solo_elapsed_ms += delta * 1000.0

	var state := "idle"
	if _finish_ms >= 0.0:
		state = "finished"
	elif _solo_running:
		state = "running"
	_hud.set_time(_elapsed_ms(), state)
	_hud.set_remaining(-1.0)
	_hud.set_center("")
	_hud.set_status("Course : connexion au serveur…" if not _client.host.is_empty() else "")


# ---------------------------------------------------------------- Mode course

func _on_server_connected() -> void:
	ModLoaderLog.info("Connecté au serveur de course", LOG_NAME)
	_sent_status = ""
	var splits := []
	for split in _splits:
		splits.append({"cp": split.id, "ms": split.ms})
	_client.send({
		"t": "hello",
		"id": _player_id,
		"name": _player_name,
		"race": _race_id,
		"splits": splits,
		"finish_ms": _finish_ms,
	})


func _on_server_disconnected() -> void:
	ModLoaderLog.warning("Déconnecté du serveur de course", LOG_NAME)


func _on_server_message(msg: Dictionary) -> void:
	match msg.get("t"):
		"state":
			_apply_race_state(msg)
		"restore":
			_restore_results(msg)
		"role":
			_is_admin = bool(msg.get("admin", false))
			if _is_admin:
				ModLoaderLog.info("Admin (PC du serveur) : F1 = téléportation avant l'OVNI", LOG_NAME)
		"order":
			_apply_order_check(msg)
		"verdict":
			_apply_verdict(msg)


static func _cp_list(cps: Array, max_shown := 3) -> String:
	var parts := []
	for i in mini(cps.size(), max_shown):
		parts.append("CP %d %s" % [int(cps[i].get("idx", 0)), str(cps[i].get("label", ""))])
	var text := ", ".join(parts)
	if cps.size() > max_shown:
		text += " et %d autre(s)" % (cps.size() - max_shown)
	return text


# Le serveur signale les CP sautés : CP franchi avant d'autres CP qui le précèdent dans le parcours.
# Revalider ces CP ensuite est accepté : la liste se vide et le message disparaît.
func _apply_order_check(msg: Dictionary) -> void:
	if int(msg.get("race", -1)) != _race_id:
		return
	var skipped: Array = msg.get("skipped", [])
	var furthest = msg.get("furthest")
	if skipped.is_empty() or not (furthest is Dictionary):
		_order_warning = ""
	else:
		_order_warning = "⚠ CP %d franchi avant %s\nRetourne les valider, sinon disqualification à l'arrivée" % [
			int(furthest.get("idx", 0)), _cp_list(skipped)]
		ModLoaderLog.warning(_order_warning.replace("\n", " — "), LOG_NAME)
	_update_warning()


# Verdict du serveur à l'arrivée : disqualifié si des CP du parcours n'ont pas été franchis.
func _apply_verdict(msg: Dictionary) -> void:
	if int(msg.get("race", -1)) != _race_id:
		return
	var was_dsq := _dsq
	_dsq = bool(msg.get("dsq", false))
	_dsq_missing = msg.get("missing", [])
	if _dsq and not was_dsq:
		_finish_banner_until = _client.local_ms() + 5000.0
		ModLoaderLog.warning("DISQUALIFIÉ : %d CP manquant(s)" % _dsq_missing.size(), LOG_NAME)
	_update_warning()


func _update_warning() -> void:
	if _dsq:
		_hud.set_warning("DISQUALIFIÉ : %d CP manquant(s)\n%s" % [_dsq_missing.size(), _cp_list(_dsq_missing)], _hud.COLOR_WARNING)
	elif not _order_warning.is_empty():
		_hud.set_warning(_order_warning, Color(1.0, 0.65, 0.2))
	else:
		_hud.set_warning("")


# Le serveur renvoie nos résultats de la course en cours (ex. jeu relancé après un plantage).
func _restore_results(msg: Dictionary) -> void:
	if int(msg.get("race", -1)) != _race_id:
		return
	var known := {}
	for split in _splits:
		known[split.id] = true
	for split in msg.get("splits", []):
		var id := str(split.get("cp", ""))
		if not id.is_empty() and not known.has(id):
			_splits.append(_make_split(id, float(split.get("ms", 0.0))))
	_splits.sort_custom(func(a, b): return a.ms < b.ms)
	_refresh_splits()
	var finish := float(msg.get("finish_ms", -1.0))
	if finish >= 0.0 and _finish_ms < 0.0:
		_finish_ms = finish
		_restarted_after_finish = _in_game
	ModLoaderLog.info("Résultats récupérés du serveur : %d checkpoint(s)%s" % [_splits.size(), ", arrivé" if _finish_ms >= 0.0 else ""], LOG_NAME)


func _apply_race_state(msg: Dictionary) -> void:
	var race_id := int(msg.get("race", 0))
	var phase := str(msg.get("phase", "lobby"))

	if race_id != _race_id:
		# Nouvelle course : on efface les résultats et on renvoie au menu ceux qui ont déjà roulé.
		if _race_known and _in_game and _raced_this_race and _scene:
			ModLoaderLog.info("Nouvelle course : retour au menu principal", LOG_NAME)
			_scene.call_deferred("main_menu_reset")
		_race_id = race_id
		_raced_this_race = false
		_last_countdown_number = -1
		_reset_run()

	_race_known = true
	_race_phase = phase
	_race_start_at = float(msg.get("start_at", 0.0))
	_race_release_at = float(msg.get("release_at", _race_start_at))
	_race_frozen_elapsed = float(msg.get("frozen_elapsed", 0.0))
	_race_end_reason = str(msg.get("end_reason", ""))
	_race_duration_ms = float(msg.get("duration_ms", 0.0))


func _update_race() -> void:
	var now: float = _client.server_now_ms()
	var elapsed := _race_elapsed(now)
	var lock := false
	var center := ""
	var center_color := Color.WHITE
	var state := "idle"

	match _race_phase:
		"lobby":
			lock = _in_game
			if _in_game:
				center = "En attente du départ…"
		"paused":
			lock = _in_game
			center = "PAUSE"
			center_color = Color(0.42, 0.69, 1.0)
		"finished":
			lock = _in_game
			if _finish_ms >= 0.0:
				state = "finished"
			else:
				state = "timeout"
				_timed_out = true
				center = {"stop": "COURSE ARRÊTÉE", "all_finished": "COURSE TERMINÉE"}.get(_race_end_reason, "TEMPS ÉCOULÉ")
				center_color = _hud.COLOR_WARNING
		"running":
			var until_release := _race_release_at - now
			if until_release > 0.0:
				# Compte à rebours du départ ou de la reprise après une pause
				lock = _in_game
				var number := ceili(until_release / 1000.0)
				if number <= 5:
					center = str(number)
					if number != _last_countdown_number:
						_play(_number_sound)
				elif _in_game:
					center = "Préparez-vous…"
				_last_countdown_number = number
			else:
				if _last_countdown_number > 0:
					_last_countdown_number = 0
					_play(_go_sound)
				if _in_game:
					_raced_this_race = true
				if _finish_ms >= 0.0:
					state = "finished"
				elif _race_duration_ms > 0.0 and elapsed >= _race_duration_ms:
					state = "timeout"
					lock = _in_game
					center = "TEMPS ÉCOULÉ"
					center_color = _hud.COLOR_WARNING
					if not _timed_out:
						_timed_out = true
						ModLoaderLog.info("Temps écoulé", LOG_NAME)
				elif _in_game:
					state = "running"
					if -until_release < GO_DISPLAY_MS:
						center = "GO !"
						center_color = Color(0.4, 1.0, 0.4)

	if _finish_ms >= 0.0:
		# Arrivé : pas gelé, pour laisser jouer la fin du jeu (décollage de l'OVNI)…
		# sauf s'il relance Start pendant la course : pas de deuxième tentative.
		lock = _in_game and _restarted_after_finish
		# Disqualifié (arrivé sans tous les CP) : chrono en rouge.
		if _dsq:
			state = "dsq"
		if _client.local_ms() < _finish_banner_until:
			center = "DISQUALIFIÉ" if _dsq else "ARRIVÉE  " + _hud.format_time(_finish_ms)
			center_color = _hud.COLOR_WARNING if _dsq else _hud.COLOR_FINISHED
		elif lock and center.is_empty():
			center = ("Disqualifié : " if _dsq else "Déjà arrivé : ") + _hud.format_time(_finish_ms)
			center_color = _hud.COLOR_WARNING if _dsq else _hud.COLOR_FINISHED

	_set_locked(lock)
	_hud.set_time(_elapsed_ms(), state)
	if _race_duration_ms > 0.0:
		# Arrondi au-dessus : on affiche 00:01 jusqu'à la toute dernière seconde.
		var remaining := maxf(_race_duration_ms - elapsed, 0.0)
		_hud.set_remaining(ceilf(remaining / 1000.0) * 1000.0)
	else:
		_hud.set_remaining(-1.0)
	_hud.set_center(center, center_color)
	var status := "● Course en ligne" if _client.is_online() else "○ Serveur déconnecté – reconnexion…"
	if _is_admin:
		status += "  ·  Admin : F1 = fin"
	_hud.set_status(status)


func _play(player: Node) -> void:
	if player and is_instance_valid(player) and player.has_method("play"):
		player.call("play")


func _report_status() -> void:
	if not _client.is_online():
		return
	var status := "menu"
	if _finish_ms >= 0.0:
		# Une arrivée est définitive, même de retour au menu.
		status = "finished"
	elif _in_game:
		if _timed_out:
			status = "stopped" if _race_end_reason == "stop" else "timeout"
		elif _is_race_mode() and _race_phase != "lobby" and _raced_this_race:
			status = "racing"
		else:
			status = "ready"
	if status != _sent_status:
		_sent_status = status
		_client.send({"t": "status", "race": _race_id, "status": status})
