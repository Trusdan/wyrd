extends GutTest

## Host functions registered before load_content compile in statements and conditions.


const _COINS := """language 1
facts
  purse.coins : int stored

role payer
  eligibility: coins_of(candidate) >= 4

quest purse "Purse"
  start when coins_of(player) >= 4
  stage take
    ~ set purse.coins = coins_of(player)
    -> done
  stage done
    waits_until purse.coins >= 0

storylet rich
  scope: bark
  speaker: any
  when: coins_of(player) >= 4
  - Enough. #line:s1
"""

const _PLAIN := """language 1
facts
  purse.coins : int stored

quest purse "Purse"
  stage take
    ~ set purse.coins = 1
    -> done
  stage done
    waits_until purse.coins >= 0
"""

const _GEMS := """language 1
facts
  purse.coins : int stored

quest purse "Purse"
  stage take
    ~ set purse.coins = gems_of(player)
"""

const _BAD_CALLS := """language 1
facts
  purse.coins : int stored

quest purse "Purse"
  start when coins_of()
  stage take
    ~ set purse.coins = coins_of(player, player)

storylet rich
  scope: bark
  speaker: any
  when: coins_of(1)
  - No. #line:s1
"""

const _ALIVE := """language 1
facts
  flag.on : bool stored

quest q "Q"
  stage a
    ~ set flag.on = alive(player)
"""

const _CHECK_OK := """language 1
quest gate "Gate"
  stage only
    journal: Ready. #line:j1
"""

const _NO_READER := "res://tests/fixtures/no_reader/sample.wyrd"


func test_statement_and_condition_return_the_registered_value() -> void:
	var box := {"n": 7}
	var runtime := WyrdRuntime.new()
	assert_true(runtime.register_function(&"coins_of", _coins(box), [&"entity"], &"int"))
	var report := _load(runtime, _write(_COINS))
	assert_true(report.ok, report.diagnostics.format())
	assert_false(_has(report, "E_UNKNOWN_FUNCTION"))
	var effect := _set_effect(runtime)
	assert_not_null(effect)
	var ops := "\n".join(WyrdOpcodes.disasm(effect.value.code, effect.value.consts))
	assert_true(ops.contains("CALL \"coins_of\""), ops)
	assert_eq(runtime.eval_value(effect.value), 7)
	var storylet: WyrdStoryletDef = runtime.content().storylets["rich"]
	assert_true(runtime.eval_storylet(storylet.condition, storylet.id))
	assert_true(runtime.roles.eligible(&"payer", &"player"))
	runtime.start_new_game(1)
	runtime.tick(0)
	assert_ne(runtime.quests.status("purse"), &"dormant")
	assert_eq(runtime.facts.get(&"purse.coins"), 7)
	box["n"] = 2
	assert_eq(runtime.eval_value(effect.value), 2)
	assert_false(runtime.eval_storylet(storylet.condition, storylet.id))
	assert_false(runtime.roles.eligible(&"payer", &"player"))
	runtime.effects.quest_id = "purse"
	assert_eq(runtime.effects.run_one(effect), "")
	assert_eq(runtime.facts.get(&"purse.coins"), 2)
	assert_engine_error_count(0)


func test_unregistered_name_is_still_unknown() -> void:
	var runtime := WyrdRuntime.new()
	assert_true(runtime.register_function(&"coins_of", _coins({"n": 7}), [&"entity"], &"int"))
	var report := _load(runtime, _write(_GEMS))
	assert_false(report.ok)
	assert_true(_has(report, "E_UNKNOWN_FUNCTION"))
	assert_true(report.diagnostics.format().contains("gems_of"))
	assert_null(runtime.content())


func test_registered_call_is_checked_like_a_builtin() -> void:
	var runtime := WyrdRuntime.new()
	assert_true(runtime.register_function(&"coins_of", _coins({"n": 7}), [&"entity"], &"int"))
	var report := _load(runtime, _write(_BAD_CALLS))
	assert_false(report.ok)
	assert_false(_has(report, "E_UNKNOWN_FUNCTION"))
	assert_gte(_count(report, "E_ARG_TYPE"), 3)
	assert_null(runtime.content())


func test_builtin_and_reserved_names_cannot_be_shadowed() -> void:
	var runtime := WyrdRuntime.new()
	var fn := func(_args: Array) -> Variant: return true
	var rows: Array = [
		{"name": &"exists", "args": [&"entity"], "ret": &"bool"},
		{"name": &"attr", "args": [&"entity", &"symbol"], "ret": &"symbol"},
		{"name": &"role", "args": [&"entity"], "ret": &"symbol"},
		{"name": &"quest", "args": [&"symbol"], "ret": &"symbol"},
		{"name": &"stage", "args": [&"symbol"], "ret": &"symbol"},
		{"name": &"seen", "args": [&"symbol"], "ret": &"bool"},
		{"name": &"alive", "args": [&"entity"], "ret": &"bool"},
	]
	for row in rows:
		var name := StringName(row["name"])
		assert_false(runtime.register_function(name, fn, row["args"], row["ret"]), String(name))
		assert_push_error("already registered")
		assert_false(runtime.register_function(name, fn, [&"int"], row["ret"]), String(name))
		assert_push_error("does not match")
	var reserved := _load(runtime, _NO_READER)
	assert_true(reserved.ok, reserved.diagnostics.format())
	assert_eq(_count(reserved, "W_BUILTIN_NO_READER"), 3)
	runtime.start_new_game(1)
	var gate: WyrdQuestDef = runtime.content().quests["gate"]
	assert_false(runtime.eval_bool(gate.stages[0].waits_until))
	var alive := _load(runtime, _write(_ALIVE))
	assert_true(alive.ok, alive.diagnostics.format())
	runtime.start_new_game(1)
	var effect := _effect_named(runtime, "q", &"set")
	runtime.effects.quest_id = "q"
	assert_eq(runtime.effects.run_one(effect), "")
	assert_eq(runtime.facts.get(&"flag.on"), false)
	assert_engine_error_count(0)


func test_load_before_register_fails_until_load_content_runs_again() -> void:
	var runtime := WyrdRuntime.new()
	var path := _write(_COINS)
	var early := _load(runtime, path)
	assert_false(early.ok)
	assert_true(_has(early, "E_UNKNOWN_FUNCTION"))
	assert_null(runtime.content())
	var box := {"n": 7}
	assert_true(runtime.register_function(&"coins_of", _coins(box), [&"entity"], &"int"))
	assert_null(runtime.content())
	var later := _load(runtime, path)
	assert_true(later.ok, later.diagnostics.format())
	assert_false(_has(later, "E_UNKNOWN_FUNCTION"))
	runtime.start_new_game(1)
	runtime.tick(0)
	assert_eq(runtime.facts.get(&"purse.coins"), 7)
	assert_engine_error_count(0)


func test_registration_does_not_recompile_loaded_content() -> void:
	var runtime := WyrdRuntime.new()
	var first := _load(runtime, _write(_PLAIN))
	assert_true(first.ok, first.diagnostics.format())
	var loaded := runtime.content()
	assert_true(runtime.register_function(&"coins_of", _coins({"n": 9}), [&"entity"], &"int"))
	assert_same(runtime.content(), loaded)
	runtime.start_new_game(1)
	runtime.tick(0)
	assert_eq(runtime.facts.get(&"purse.coins"), 1)
	var second := _load(runtime, _write(_COINS))
	assert_true(second.ok, second.diagnostics.format())
	runtime.start_new_game(1)
	runtime.tick(0)
	assert_eq(runtime.facts.get(&"purse.coins"), 9)
	assert_engine_error_count(0)


func test_define_and_load_state_see_functions_registered_beforehand() -> void:
	var box := {"n": 7}
	var runtime := WyrdRuntime.new()
	assert_true(runtime.register_function(&"coins_of", _coins(box), [&"entity"], &"int"))
	runtime.roles.define(&"payer", "none", false, -1, "", "coins_of(candidate) >= 4")
	assert_true(runtime.roles.eligible(&"payer", &"player"))
	box["n"] = 0
	assert_false(runtime.roles.eligible(&"payer", &"player"))
	box["n"] = 7
	var path := _write(_COINS)
	var loaded := _load(runtime, path)
	assert_true(loaded.ok, loaded.diagnostics.format())
	runtime.start_new_game(4)
	var saved: Variant = JSON.parse_string(JSON.stringify(runtime.save_state()))
	assert_true(saved is Dictionary)
	var fresh := WyrdRuntime.new()
	var again := {"n": 7}
	assert_true(fresh.register_function(&"coins_of", _coins(again), [&"entity"], &"int"))
	assert_true(_load(fresh, path).ok)
	var report := fresh.load_state(saved)
	assert_true(report.ok, report.diagnostics.format())
	assert_true(fresh.roles.eligible(&"payer", &"player"))
	again["n"] = 1
	assert_false(fresh.roles.eligible(&"payer", &"player"))
	assert_engine_error_count(0)


func test_check_strict_ignores_host_functions_and_keeps_valid_content() -> void:
	var plain: Dictionary = WyrdCli.execute(PackedStringArray(["check", "--strict", _write(_CHECK_OK)]))
	assert_eq(int(plain["exit_code"]), 0, str(plain["output"]))
	assert_false(str(plain["output"]).contains("error["), str(plain["output"]))
	var host: Dictionary = WyrdCli.execute(PackedStringArray(["check", _write(_COINS)]))
	assert_eq(int(host["exit_code"]), 1, str(host["output"]))
	assert_true(str(host["output"]).contains("error[E_UNKNOWN_FUNCTION]"), str(host["output"]))
	var strict: Dictionary = WyrdCli.execute(PackedStringArray(["check", "--strict", _write(_COINS)]))
	assert_eq(int(strict["exit_code"]), 1, str(strict["output"]))
	assert_true(str(strict["output"]).contains("error[E_UNKNOWN_FUNCTION]"), str(strict["output"]))


func _coins(box: Dictionary) -> Callable:
	return func(_args: Array) -> int: return int(box["n"])


func _write(body: String) -> String:
	var path := "user://wyrd_host_fn_%d.wyrd" % body.hash()
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(file, path)
	file.store_string(body)
	file.close()
	return path


func _load(runtime: WyrdRuntime, path: String) -> WyrdLoadReport:
	var manifest := WyrdContentManifest.new()
	manifest.pack_id = &"hostfn"
	manifest.language_version = 1
	manifest.files = PackedStringArray([path])
	return runtime.load_content(manifest)


func _has(report: WyrdLoadReport, code: String) -> bool:
	return _count(report, code) > 0


func _count(report: WyrdLoadReport, code: String) -> int:
	var found := 0
	for item in report.diagnostics.items:
		if String(item.code) == code:
			found += 1
	return found


func _set_effect(runtime: WyrdRuntime) -> WyrdEffectDef:
	return _effect_named(runtime, "purse", &"set")


func _effect_named(runtime: WyrdRuntime, quest_id: String, kind: StringName) -> WyrdEffectDef:
	var quest: WyrdQuestDef = runtime.content().quests[quest_id]
	for stage in quest.stages:
		for effect in stage.effects:
			var row := effect as WyrdEffectDef
			if row != null and row.kind == kind:
				return row
	return null
