extends Node2D

const COLOR_LIGHT = Color("#ebecd0")
const COLOR_DARK = Color("#779556")
const SQUARE_SIZE = 75
const BOARD_OFFSET = Vector2(60, 100)

@onready var grid_container = $GridContainer
@onready var eval_label = $EvalLabel

var motor_pid: int = -1
var motor_pipes: Dictionary = {}
var move_history: Array[String] = []
var pending_move: String = "" 
var is_waiting_for_legal_check: bool = false
var output_buffer: String = ""

var starting_board = [
	["bR", "bN", "bB", "bQ", "bK", "bB", "bN", "bR"],
	["bP", "bP", "bP", "bP", "bP", "bP", "bP", "bP"],
	["",   "",   "",   "",   "",   "",   "",   ""],
	["",   "",   "",   "",   "",   "",   "",   ""],
	["",   "",   "",   "",   "",   "",   "",   ""],
	["",   "",   "",   "",   "",   "",   "",   ""],
	["wP", "wP", "wP", "wP", "wP", "wP", "wP", "wP"],
	["wR", "wN", "wB", "wQ", "wK", "wB", "wN", "wR"]
]

var dragging_piece: Sprite2D = null
var original_square_pos = Vector2.ZERO
var original_global_pos = Vector2.ZERO
var is_promoting: bool = false
var en_passant_target_notation: String = "" 
var promotion_from_pos: Vector2 = Vector2.ZERO
var promotion_to_pos: Vector2 = Vector2.ZERO
var promotion_popup: HBoxContainer = null
var is_board_flipped: bool = false 
var depth_spinbox: SpinBox = null
var active_promotion_piece: String = "q"
var is_debug_sandbox_mode: bool = false
var current_board_fen: String = ""
var fen_input_field: LineEdit = null
var fen_load_btn: Button = null
var time_spinbox: SpinBox = null
var promo_hbox: HBoxContainer = null

var engine_searching: bool = false
var stale_bestmoves: int = 0
var search_side: String = "w"
var last_search_depth: int = 0

var game_over: bool = false
var san_moves: Array[String] = []
var queries_pending: int = 0
var stale_replies: int = 0
var awaiting_status: bool = false
var last_move_by_human: bool = false
var move_list_label: RichTextLabel = null
var legal_moves: Array[String] = []
var result_label: Label = null

func _ready():
	DisplayServer.window_set_size(Vector2i(1280, 800))

	var list_title = Label.new()
	list_title.text = "Hamleler"
	list_title.position = Vector2(680, 70)
	add_child(list_title)
	move_list_label = RichTextLabel.new()
	move_list_label.position = Vector2(680, 100)
	move_list_label.size = Vector2(155, 600)
	move_list_label.scroll_following = true
	move_list_label.selection_enabled = true
	add_child(move_list_label)

	result_label = Label.new()
	result_label.position = Vector2(850, 95)
	result_label.add_theme_font_size_override("font_size", 20)
	result_label.text = ""
	add_child(result_label)

	var menu_container = VBoxContainer.new()
	menu_container.position = Vector2(850, 150)
	menu_container.add_theme_constant_override("separation", 15)
	add_child(menu_container)
	
	var level_container = HBoxContainer.new()
	level_container.add_theme_constant_override("separation", 10)
	
	var level_label = Label.new()
	level_label.text = "Max Depth:"
	level_container.add_child(level_label)
	
	depth_spinbox = SpinBox.new()
	depth_spinbox.min_value = 1
	depth_spinbox.max_value = 40
	depth_spinbox.value = 20
	depth_spinbox.step = 1
	depth_spinbox.custom_minimum_size = Vector2(100, 35)
	level_container.add_child(depth_spinbox)
	menu_container.add_child(level_container)

	var time_container = HBoxContainer.new()
	time_container.add_theme_constant_override("separation", 10)
	var time_label = Label.new()
	time_label.text = "Süre (sn):"
	time_container.add_child(time_label)
	time_spinbox = SpinBox.new()
	time_spinbox.min_value = 0.1
	time_spinbox.max_value = 60.0
	time_spinbox.step = 0.1
	time_spinbox.value = 3.0
	time_spinbox.custom_minimum_size = Vector2(100, 35)
	time_container.add_child(time_spinbox)
	menu_container.add_child(time_container)

	var mode_button = Button.new()
	mode_button.text = "Mod: İnsan vs Bot" if not is_debug_sandbox_mode else "Mod: İnsan vs İnsan"
	mode_button.custom_minimum_size = Vector2(200, 45)
	mode_button.pressed.connect(func():
		is_debug_sandbox_mode = !is_debug_sandbox_mode
		mode_button.text = "Mod: İnsan vs Bot" if not is_debug_sandbox_mode else "Mod: İnsan vs İnsan"
		print("[Sistem]: Oyun modu değiştirildi! Sandbox: ", is_debug_sandbox_mode)
		if can_start_bot():
			trigger_engine_search()
	)
	menu_container.add_child(mode_button)
	
	var flip_button = Button.new()
	flip_button.text = "Tahtayı Çevir (Flip)"
	flip_button.custom_minimum_size = Vector2(200, 45)
	flip_button.pressed.connect(self.flip_board)
	menu_container.add_child(flip_button)
	
	var restart_button = Button.new()
	restart_button.text = "Yeni Oyun (Restart)"
	restart_button.custom_minimum_size = Vector2(200, 45)
	restart_button.pressed.connect(self.restart_game)
	menu_container.add_child(restart_button)

	var fen_label = Label.new()
	fen_label.text = "FEN Pozisyonu Yükle:"
	menu_container.add_child(fen_label)
	
	var fen_hbox = HBoxContainer.new()
	fen_hbox.add_theme_constant_override("separation", 10)
	menu_container.add_child(fen_hbox)
	
	fen_input_field = LineEdit.new()
	fen_input_field.placeholder_text = "FEN String yapıştırın..."
	fen_input_field.custom_minimum_size = Vector2(250, 40)
	fen_hbox.add_child(fen_input_field)
	
	fen_load_btn = Button.new()
	fen_load_btn.text = "Yükle"
	fen_load_btn.custom_minimum_size = Vector2(80, 40)
	fen_load_btn.pressed.connect(self.load_custom_fen)
	fen_hbox.add_child(fen_load_btn)

	var promo_label = Label.new()
	promo_label.text = "Piyon Terfi Tercihi:"
	menu_container.add_child(promo_label)
	
	promo_hbox = HBoxContainer.new()
	promo_hbox.add_theme_constant_override("separation", 10)
	menu_container.add_child(promo_hbox)
	
	var human_color = "b" if is_board_flipped else "w"
	var promo_options = {"q": human_color + "Q", "r": human_color + "R", "b": human_color + "B", "n": human_color + "N"}
	
	for key in promo_options:
		var btn = TextureButton.new()
		var path = "res://" + promo_options[key] + ".svg"
		if ResourceLoader.exists(path):
			btn.texture_normal = load(path)
			btn.custom_minimum_size = Vector2(45, 45)
			btn.ignore_texture_size = true
			btn.stretch_mode = TextureButton.STRETCH_SCALE
			btn.mouse_filter = Control.MOUSE_FILTER_STOP
			
			if key == active_promotion_piece:
				btn.modulate = Color(1, 1, 1, 1)
			else:
				btn.modulate = Color(1, 1, 1, 0.4)
				
			btn.pressed.connect(func():
				active_promotion_piece = key
				for b in promo_hbox.get_children():
					b.modulate = Color(1, 1, 1, 0.4)
				btn.modulate = Color(1, 1, 1, 1)
				print("[Sistem]: Terfi tercihi değiştirildi: ", key.to_upper())
			)
			promo_hbox.add_child(btn)

	if eval_label:
		eval_label.position = Vector2(850, 50) 
		eval_label.text = "0.00"
	
	grid_container.columns = 8
	grid_container.add_theme_constant_override("h_separation", 0)
	grid_container.add_theme_constant_override("v_separation", 0)
	grid_container.position = BOARD_OFFSET
	
	current_board_fen = generate_fen_from_array(starting_board)
	
	setup_board()
	start_chess_engine()
	request_status()

func _exit_tree():
	if motor_pid != -1:
		send_to_engine("quit")
		OS.kill(motor_pid)

func start_chess_engine():
	var engine_path = OS.get_executable_path().get_base_dir() + "/Botkut.exe"
	if not FileAccess.file_exists(engine_path):
		engine_path = ProjectSettings.globalize_path("res://Botkut.exe")
		
	if FileAccess.file_exists(engine_path):
		motor_pipes = OS.execute_with_pipe(engine_path, [])
		if motor_pipes.has("stdio"):
			motor_pid = motor_pipes["pid"]
			print("Botkut başarıyla başlatıldı! PID: ", motor_pid)
			send_to_engine("uci")
			send_to_engine("isready")
			send_to_engine("ucinewgame")
	else:
		print("HATA: Botkut.exe proje klasöründe bulunamadı!")

func send_to_engine(command: String):
	if motor_pipes.has("stdio"):
		var pipe = motor_pipes["stdio"]
		pipe.store_line(command)
		pipe.flush() 

func _process(_delta):
	if dragging_piece != null and is_instance_valid(dragging_piece):
		dragging_piece.global_position = get_global_mouse_position()
	check_engine_output()

func check_engine_output():
	if motor_pipes.has("stdio"):
		var pipe = motor_pipes["stdio"]
		if pipe is FileAccess and pipe.is_open():
			while pipe.get_position() < pipe.get_length():
				var character = char(pipe.get_8()) 
				if character == "\n" or character == "\r":
					var final_line = output_buffer.strip_edges()
					output_buffer = "" 
					if final_line != "":
						process_engine_line(final_line)
				else:
					output_buffer += character

func generate_fen_from_array(board_array: Array) -> String:
	var fen_rows = []
	for row in range(8):
		var fen_row = ""
		var empty_count = 0
		for col in range(8):
			var piece = board_array[row][col]
			if piece == "":
				empty_count += 1
			else:
				if empty_count > 0:
					fen_row += str(empty_count)
					empty_count = 0
				var color_char = piece.substr(0, 1)
				var type_char = piece.substr(1, 1)
				if color_char == "w":
					fen_row += type_char.to_upper()
				else:
					fen_row += type_char.to_lower()
		if empty_count > 0:
			fen_row += str(empty_count)
		fen_rows.append(fen_row)
	
	var fen_string = "/".join(fen_rows)
	fen_string += " w KQkq - 0 1"
	return fen_string

func load_custom_fen():
	if fen_input_field == null or fen_load_btn == null: return
	var raw_fen = fen_input_field.text.strip_edges()
	if raw_fen == "": return
	
	var fen_regex = RegEx.new()
	fen_regex.compile(r"^((?:[rnbqkpRNBQKP1-8]+/){7}[rnbqkpRNBQKP1-8]+)\s+([bw])\s+(-|[KQkq]{1,4})\s+(-|[a-h][36])(?:\s+(\d+)\s+(\d+))?$")

	var regex_match = fen_regex.search(raw_fen)
	if not regex_match:
		print("[HATA]: Geçersiz FEN formatı! Girdi resmi satranç standartlarına uymuyor.")
		fen_load_btn.modulate = Color(1, 0.3, 0.3)
		return
	var board_part = regex_match.get_string(1)
	if board_part.count("K") != 1 or board_part.count("k") != 1:
		print("[HATA]: FEN'de iki tarafta da tam bir şah olmalı!")
		fen_load_btn.modulate = Color(1, 0.3, 0.3)
		return
	var halfmove = regex_match.get_string(5) if regex_match.get_string(5) != "" else "0"
	var fullmove = regex_match.get_string(6) if regex_match.get_string(6) != "" else "1"
	raw_fen = " ".join([board_part, regex_match.get_string(2), regex_match.get_string(3),
						regex_match.get_string(4), halfmove, fullmove])

	var parts = raw_fen.split(" ")
	var fen_rows = parts[0].split("/")
	
	for row_idx in range(8):
		var current_row_str = fen_rows[row_idx]
		var square_count_in_row = 0
		for char_idx in range(current_row_str.length()):
			var ch = current_row_str[char_idx]
			if ch.is_valid_int():
				square_count_in_row += int(ch)
			else:
				square_count_in_row += 1
		if square_count_in_row != 8:
			print("[HATA]: Satırdaki kare sayısı 8 olmak zorundadır! Hatalı satır: ", row_idx + 1)
			fen_load_btn.modulate = Color(1, 0.3, 0.3)
			return
			
	print("[Sistem]: Özel FEN başarıyla doğrulandı ve yükleniyor: ", raw_fen)
	fen_load_btn.modulate = Color(1, 1, 1)

	cancel_search()
	move_history.clear()
	is_waiting_for_legal_check = false
	dragging_piece = null
	pending_move = ""
	current_board_fen = raw_fen
	
	for child in grid_container.get_children():
		grid_container.remove_child(child)
		child.queue_free()
		
	for row in range(8):
		var fen_row = fen_rows[row]
		var col = 0
		var i = 0
		
		while i < fen_row.length() and col < 8:
			var c = fen_row[i]
			if c.is_valid_int():
				var empty_squares = int(c)
				for s in range(empty_squares):
					if col < 8:
						var square = ColorRect.new()
						square.custom_minimum_size = Vector2(SQUARE_SIZE, SQUARE_SIZE)
						square.color = COLOR_LIGHT if (row + col) % 2 == 0 else COLOR_DARK
						grid_container.add_child(square)
						col += 1
			else:
				var square = ColorRect.new()
				square.custom_minimum_size = Vector2(SQUARE_SIZE, SQUARE_SIZE)
				square.color = COLOR_LIGHT if (row + col) % 2 == 0 else COLOR_DARK
				grid_container.add_child(square)
				
				var piece_color = "w" if c == c.to_upper() else "b"
				var piece_type = c.to_upper()
				var piece_name = piece_color + piece_type
				
				var piece_sprite = Sprite2D.new()
				var path = "res://" + piece_name + ".svg"
				if ResourceLoader.exists(path):
					piece_sprite.texture = load(path)
					piece_sprite.position = Vector2(SQUARE_SIZE / 2, SQUARE_SIZE / 2)
					piece_sprite.scale = Vector2(SQUARE_SIZE / 64.0, SQUARE_SIZE / 64.0)
					piece_sprite.set_meta("piece_name", piece_name)
					piece_sprite.centered = true
					piece_sprite.rotation = PI if is_board_flipped else 0.0
					square.add_child(piece_sprite)
				col += 1
			i += 1
			
	send_to_engine("ucinewgame")
	send_to_engine("position fen " + current_board_fen)
	eval_label.text = "0.00"
	eval_label.modulate = Color.GRAY
	reset_game_record()

	last_move_by_human = false
	request_status()

func side_to_move() -> String:
	var start = "w"
	var fen_parts = current_board_fen.split(" ")
	if fen_parts.size() > 1:
		start = fen_parts[1]
	if move_history.size() % 2 == 0:
		return start
	return "b" if start == "w" else "w"

func bot_color() -> String:
	return "w" if is_board_flipped else "b"

func is_bot_turn() -> bool:
	return not is_debug_sandbox_mode and not game_over and side_to_move() == bot_color()

func can_start_bot() -> bool:
	return is_bot_turn() and not awaiting_status and not is_waiting_for_legal_check

func position_command(plies: int) -> String:
	var cmd = "position fen " + current_board_fen
	if plies > 0:
		cmd += " moves " + " ".join(move_history.slice(0, plies))
	return cmd

func reset_game_record():
	clear_selection()
	dragging_piece = null
	game_over = false
	san_moves.clear()
	stale_replies = queries_pending
	awaiting_status = false
	if result_label:
		result_label.text = ""
	refresh_move_list()

func send_query(command: String):
	queries_pending += 1
	send_to_engine(command)

func request_status():
	awaiting_status = true
	legal_moves.clear()
	send_to_engine(position_command(move_history.size()))
	send_query("legalmoves")
	send_query("status")

func after_move_played(uci_move: String, by_human: bool):
	last_move_by_human = by_human
	send_to_engine(position_command(move_history.size() - 1))
	send_query("san " + uci_move)
	request_status()

func refresh_move_list():
	if move_list_label == null:
		return
	var fen_parts = current_board_fen.split(" ")
	var number = int(fen_parts[5]) if fen_parts.size() > 5 else 1
	var white_first = fen_parts.size() < 2 or fen_parts[1] == "w"
	var text = ""
	var i = 0
	if not white_first and san_moves.size() > 0:
		text += str(number) + "... " + san_moves[0] + "\n"
		number += 1
		i = 1
	while i < san_moves.size():
		text += str(number) + ". " + san_moves[i]
		if i + 1 < san_moves.size():
			text += "  " + san_moves[i + 1]
		text += "\n"
		number += 1
		i += 2
	move_list_label.text = text

func show_result(status: String):
	game_over = true
	cancel_search()
	var text = ""
	var score = "1/2-1/2"
	match status:
		"checkmate":
			var winner_white = side_to_move() == "b"
			score = "1-0" if winner_white else "0-1"
			text = "Mat! " + ("Beyaz" if winner_white else "Siyah") + " kazandı"
		"stalemate": text = "Pat, berabere"
		"fifty": text = "50 hamle kuralı, berabere"
		"repetition": text = "Üç kez tekrar, berabere"
		"material": text = "Yetersiz materyal, berabere"
		_: text = "Oyun bitti"
	result_label.text = text + "  (" + score + ")"
	move_list_label.text += score + "\n"
	print("[Sistem]: Oyun bitti: ", text, " ", score)

func handle_query_reply(line: String):
	queries_pending -= 1
	if stale_replies > 0:
		stale_replies -= 1
		return
	var parts = line.split(" ")
	if line.begins_with("san_result") and parts.size() >= 3:
		san_moves.append(parts[2])
		refresh_move_list()
	elif line.begins_with("legalmoves_result"):
		legal_moves.clear()
		for i in range(1, parts.size()):
			if parts[i] != "":
				legal_moves.append(parts[i])
	elif line.begins_with("status_result") and parts.size() >= 2:
		awaiting_status = false
		if parts[1] != "ongoing":
			show_result(parts[1])
		elif can_start_bot() or (is_debug_sandbox_mode and last_move_by_human):
			trigger_engine_search()

func cancel_search():
	if engine_searching:
		send_to_engine("stop")
		stale_bestmoves += 1
		engine_searching = false

func show_eval(kind: String, value: int):
	var white_value = value if search_side == "w" else -value
	if kind == "mate":
		eval_label.text = ("M" if white_value > 0 else "-M") + str(abs(white_value))
		eval_label.modulate = Color("#32ff7e") if white_value > 0 else Color("#ff6b6b")
		return
	var pawns = white_value / 100.0
	if pawns > 0:
		eval_label.text = "+%.2f" % pawns
		eval_label.modulate = Color.WHITE
	elif pawns < 0:
		eval_label.text = "-%.2f" % abs(pawns)
		eval_label.modulate = Color("#ff6b6b")
	else:
		eval_label.text = "0.00"
		eval_label.modulate = Color.GRAY

func process_engine_line(line: String):
	print("[Botkut]: ", line)

	if line.begins_with("info ") and "score" in line:
		if stale_bestmoves > 0:
			return
		var parts = line.split(" ")
		var depth_idx = parts.find("depth")
		if depth_idx != -1 and depth_idx + 1 < parts.size():
			last_search_depth = int(parts[depth_idx + 1])
		var score_idx = parts.find("score")
		if score_idx != -1 and score_idx + 2 < parts.size():
			var kind = parts[score_idx + 1]
			if kind == "cp" or kind == "mate":
				show_eval(kind, int(parts[score_idx + 2]))

	elif line.begins_with("san_result") or line.begins_with("status_result") or line.begins_with("legalmoves_result"):
		handle_query_reply(line)

	elif line.begins_with("bestmove"):
		if stale_bestmoves > 0:
			stale_bestmoves -= 1
			print("[Sistem]: Eski aramanın hamlesi yok sayıldı: ", line)
			return
		engine_searching = false
		var parts = line.split(" ")
		if parts.size() > 1 and (parts[1] == "(none)" or parts[1] == "0000"):
			eval_label.text = "Oyun bitti"
			eval_label.modulate = Color.GRAY
		elif parts.size() > 1:
			if is_debug_sandbox_mode:
				print("[Sandbox - Analiz]: Motorun bu konum için önerdiği hamle: ", parts[1])
			else:
				make_engine_move(parts[1])

func pos_to_notation(pos: Vector2) -> String:
	var files = ["a", "b", "c", "d", "e", "f", "g", "h"]
	var col_index = int(pos.x)
	var file_letter = files[col_index]
	var rank_number: int
	rank_number = 8 - int(pos.y)
	return file_letter + str(rank_number)

func basic_notation_to_pos(note: String) -> Vector2:
	var files = ["a", "b", "c", "d", "e", "f", "g", "h"]
	var ranks = ["8", "7", "6", "5", "4", "3", "2", "1"]
	var col = files.find(note.substr(0, 1))
	var row = ranks.find(note.substr(1, 1))
	return Vector2(col, row)

func _input(event):
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var local_pos = grid_container.get_local_mouse_position()
	var pos = Vector2(floor(local_pos.x / SQUARE_SIZE), floor(local_pos.y / SQUARE_SIZE))
	var on_board = pos.x >= 0 and pos.x < 8 and pos.y >= 0 and pos.y < 8
	if event.pressed:
		if on_board:
			on_square_pressed(pos)
		else:
			clear_selection()
	else:
		on_square_released(pos if on_board else NO_SQUARE)

const NO_SQUARE = Vector2(-1, -1)
var selected_pos: Vector2 = NO_SQUARE
var press_on_selected: bool = false

class HintMark extends Node2D:
	var ring: bool = false
	func _draw():
		if ring:
			draw_arc(Vector2.ZERO, 33, 0, TAU, 48, Color(0, 0, 0, 0.3), 6)
		else:
			draw_circle(Vector2.ZERO, 12, Color(0, 0, 0, 0.3))

func square_node(pos: Vector2) -> ColorRect:
	return grid_container.get_child(int(pos.y) * 8 + int(pos.x))

func piece_sprite_at(pos: Vector2) -> Sprite2D:
	for child in square_node(pos).get_children():
		if child is Sprite2D:
			return child
	return null

func human_side_to_move() -> String:
	if is_debug_sandbox_mode:
		return side_to_move()
	var human_color = "b" if is_board_flipped else "w"
	return human_color if side_to_move() == human_color else ""

func input_blocked() -> bool:
	return awaiting_status or game_over

func moves_from(pos: Vector2) -> Array[String]:
	var from = pos_to_notation(pos)
	var result: Array[String] = []
	for m in legal_moves:
		if m.begins_with(from) and (m.length() == 4 or m.ends_with("q")):
			result.append(m)
	return result

func is_target_of_selection(pos: Vector2) -> bool:
	if selected_pos == NO_SQUARE:
		return false
	var to = pos_to_notation(pos)
	for m in moves_from(selected_pos):
		if m.substr(2, 2) == to:
			return true
	return false

func square_base_color(pos: Vector2) -> Color:
	return COLOR_LIGHT if (int(pos.x) + int(pos.y)) % 2 == 0 else COLOR_DARK

func select_square(pos: Vector2):
	clear_selection()
	selected_pos = pos
	square_node(pos).color = square_base_color(pos).lerp(Color("#f6f669"), 0.6)
	for m in moves_from(pos):
		var to_pos = basic_notation_to_pos(m.substr(2, 2))
		var mark = HintMark.new()
		var moving = piece_sprite_at(pos)
		var is_pawn = moving != null and moving.get_meta("piece_name", "").ends_with("P")
		mark.ring = piece_sprite_at(to_pos) != null or (is_pawn and to_pos.x != pos.x)
		mark.position = Vector2(SQUARE_SIZE / 2.0, SQUARE_SIZE / 2.0)
		mark.set_meta("hint", true)
		square_node(to_pos).add_child(mark)

func clear_selection():
	if selected_pos != NO_SQUARE and selected_pos.x < grid_container.get_child_count():
		square_node(selected_pos).color = square_base_color(selected_pos)
	selected_pos = NO_SQUARE
	for square in grid_container.get_children():
		for child in square.get_children():
			if child.has_meta("hint"):
				square.remove_child(child)
				child.queue_free()

func hint_squares() -> Array[String]:
	var squares: Array[String] = []
	for i in range(grid_container.get_child_count()):
		for child in grid_container.get_child(i).get_children():
			if child.has_meta("hint"):
				squares.append(pos_to_notation(Vector2(i % 8, i / 8)))
	return squares

func on_square_pressed(pos: Vector2):
	if input_blocked():
		return
	if pos != selected_pos and is_target_of_selection(pos):
		try_human_move(selected_pos, pos)
		return
	var sprite = piece_sprite_at(pos)
	var side = human_side_to_move()
	if sprite == null or side == "" or not sprite.get_meta("piece_name", "").begins_with(side):
		if sprite != null and side == "":
			print("[Sistem]: Şu an sizin sıranız değil!")
		clear_selection()
		return
	press_on_selected = pos == selected_pos
	select_square(pos)
	dragging_piece = sprite
	original_square_pos = pos
	original_global_pos = sprite.global_position
	sprite.z_index = 100

func on_square_released(pos: Vector2):
	if not is_instance_valid(dragging_piece):
		dragging_piece = null
		return
	var sprite = dragging_piece
	dragging_piece = null
	sprite.z_index = 0
	if pos != NO_SQUARE and pos != original_square_pos and try_human_move(original_square_pos, pos):
		return
	sprite.position = Vector2(SQUARE_SIZE / 2.0, SQUARE_SIZE / 2.0)
	if pos == original_square_pos and press_on_selected:
		clear_selection()

func try_human_move(from_pos: Vector2, to_pos: Vector2) -> bool:
	var sprite = piece_sprite_at(from_pos)
	if sprite == null:
		return false
	var uci_move = pos_to_notation(from_pos) + pos_to_notation(to_pos)
	if sprite.get_meta("piece_name", "").ends_with("P") and (to_pos.y == 0 or to_pos.y == 7):
		uci_move += active_promotion_piece
	if not legal_moves.has(uci_move):
		print("UYARI: İllegal hamle reddedildi: ", uci_move)
		return false
	clear_selection()
	if is_instance_valid(dragging_piece):
		dragging_piece.z_index = 0
	dragging_piece = null
	apply_move_to_board(uci_move)
	move_history.append(uci_move)
	print("[Sistem] Oynanan hamle: ", uci_move)
	after_move_played(uci_move, true)
	return true

func trigger_engine_search():
	var current_depth = 20
	if depth_spinbox != null:
		current_depth = int(depth_spinbox.value)
	var move_time_ms = 3000
	if time_spinbox != null:
		move_time_ms = int(time_spinbox.value * 1000.0)

	if engine_searching:
		stale_bestmoves += 1

	var position_cmd = "position fen " + current_board_fen
	if move_history.size() > 0:
		position_cmd += " moves " + " ".join(move_history)

	search_side = side_to_move()
	last_search_depth = 0
	send_to_engine(position_cmd)
	send_to_engine("go depth " + str(current_depth) + " movetime " + str(move_time_ms))
	engine_searching = true

func make_engine_move(uci_move: String):
	if apply_move_to_board(uci_move):
		move_history.append(uci_move)
		after_move_played(uci_move, false)

func remove_sprite(sprite: Node):
	if sprite.get_parent():
		sprite.get_parent().remove_child(sprite)
	sprite.queue_free()

func apply_move_to_board(uci_move: String) -> bool:
	if uci_move.length() < 4: return false

	var from_pos = basic_notation_to_pos(uci_move.substr(0, 2))
	var to_pos = basic_notation_to_pos(uci_move.substr(2, 2))
	var from_square = grid_container.get_child(from_pos.y * 8 + from_pos.x)
	var to_square = grid_container.get_child(to_pos.y * 8 + to_pos.x)
	
	var piece_to_move: Sprite2D = null
	for child in from_square.get_children():
		if child is Sprite2D:
			piece_to_move = child
			break
			
	if piece_to_move:
		var piece_name = piece_to_move.get_meta("piece_name") if piece_to_move.has_meta("piece_name") else ""
		
		if piece_name.ends_with("P") and from_pos.x != to_pos.x:
			var has_target_piece = false
			for child in to_square.get_children():
				if child is Sprite2D:
					has_target_piece = true
					break
			
			if not has_target_piece:
				var victim_row: int = int(to_pos.y) + 1 if piece_name.begins_with("w") else int(to_pos.y) - 1
				
				if victim_row >= 0 and victim_row < 8:
					var victim_square = grid_container.get_child(victim_row * 8 + to_pos.x)
					for child in victim_square.get_children():
						if child is Sprite2D:
							remove_sprite(child)
							print("[Sistem]: En passant ile piyon alındı.")
		
		if piece_name == "wK" or piece_name == "bK": 
			if uci_move.substr(0,4) == "e1g1": move_rook_manually("h1", "f1")
			elif uci_move.substr(0,4) == "e8g8": move_rook_manually("h8", "f8")
			elif uci_move.substr(0,4) == "e1c1": move_rook_manually("a1", "d1")
			elif uci_move.substr(0,4) == "e8c8": move_rook_manually("a8", "d8")

		for child in to_square.get_children():
			if child is Sprite2D:
				remove_sprite(child)

		from_square.remove_child(piece_to_move)
		to_square.add_child(piece_to_move)
		piece_to_move.position = Vector2(SQUARE_SIZE / 2, SQUARE_SIZE / 2)
		piece_to_move.z_index = 0

		if uci_move.length() == 5:
			var promote_code = uci_move.substr(4, 1)
			var engine_color = "b" if piece_name.begins_with("b") else "w"
			var new_piece_name = engine_color + promote_code.to_upper()
			remove_sprite(piece_to_move)
			var new_sprite = Sprite2D.new()
			new_sprite.texture = load("res://" + new_piece_name + ".svg")
			new_sprite.position = Vector2(SQUARE_SIZE / 2, SQUARE_SIZE / 2)
			new_sprite.scale = Vector2(SQUARE_SIZE / 64.0, SQUARE_SIZE / 64.0)
			new_sprite.set_meta("piece_name", new_piece_name)
			new_sprite.centered = true
			new_sprite.rotation = PI if is_board_flipped else 0.0
			to_square.add_child(new_sprite)
		return true
	return false

func move_rook_manually(from_square_note: String, to_square_note: String):
	var from_pos = basic_notation_to_pos(from_square_note)
	var to_pos = basic_notation_to_pos(to_square_note)
	var from_sq = grid_container.get_child(from_pos.y * 8 + from_pos.x)
	var to_sq = grid_container.get_child(to_pos.y * 8 + to_pos.x)
	for child in from_sq.get_children():
		if child is Sprite2D:
			from_sq.remove_child(child)
			to_sq.add_child(child)
			child.position = Vector2(SQUARE_SIZE / 2, SQUARE_SIZE / 2)
			break

func setup_board():
	for child in grid_container.get_children():
		grid_container.remove_child(child)
		child.queue_free()
	for row in range(8):
		for col in range(8):
			var square = ColorRect.new()
			square.custom_minimum_size = Vector2(SQUARE_SIZE, SQUARE_SIZE)
			square.color = COLOR_LIGHT if (row + col) % 2 == 0 else COLOR_DARK
			grid_container.add_child(square)
			var piece_name = starting_board[row][col]
			if piece_name != "":
				var piece_sprite = Sprite2D.new()
				var path = "res://" + piece_name + ".svg"
				if ResourceLoader.exists(path):
					piece_sprite.texture = load(path)
					piece_sprite.position = Vector2(SQUARE_SIZE / 2, SQUARE_SIZE / 2)
					piece_sprite.scale = Vector2(SQUARE_SIZE / 64.0, SQUARE_SIZE / 64.0)
					piece_sprite.set_meta("piece_name", piece_name)
					piece_sprite.centered = true
					piece_sprite.rotation = PI if is_board_flipped else 0.0
					square.add_child(piece_sprite)

func flip_board():
	clear_selection()
	is_board_flipped = !is_board_flipped
	grid_container.pivot_offset = Vector2(SQUARE_SIZE * 4, SQUARE_SIZE * 4)
	grid_container.rotation = PI if is_board_flipped else 0.0
	for square in grid_container.get_children():
		for child in square.get_children():
			if child is Sprite2D:
				child.centered = true
				child.rotation = PI if is_board_flipped else 0.0
				
	if promo_hbox:
		var human_color = "b" if is_board_flipped else "w"
		var promo_options = {"q": human_color + "Q", "r": human_color + "R", "b": human_color + "B", "n": human_color + "N"}
		var buttons = promo_hbox.get_children()
		var keys = ["q", "r", "b", "n"]

		for i in range(buttons.size()):
			if buttons[i] is TextureButton:
				var key = keys[i]
				var path = "res://" + promo_options[key] + ".svg"
				if ResourceLoader.exists(path):
					buttons[i].texture_normal = load(path)

	cancel_search()
	if can_start_bot():
		print("[Sistem]: Taraflar değişti, sıra Botkut'ta, düşünüyor...")
		trigger_engine_search()

func restart_game():
	print("[Sistem]: Oyun yeniden başlatılıyor...")
	cancel_search()
	move_history.clear()
	en_passant_target_notation = ""
	is_waiting_for_legal_check = false
	dragging_piece = null
	pending_move = ""
	current_board_fen = generate_fen_from_array(starting_board)
	setup_board()
	send_to_engine("ucinewgame")
	send_to_engine("position fen " + current_board_fen)
	eval_label.text = "0.00"
	eval_label.modulate = Color.GRAY
	reset_game_record()
	last_move_by_human = false
	request_status()
