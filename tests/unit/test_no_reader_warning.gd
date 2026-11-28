extends GutTest

## Compile warning for built-in names that have no reader.


const _FIXTURE := "res://tests/fixtures/no_reader/sample.wyrd"
const _CODE := WyrdDiagnostic.W_BUILTIN_NO_READER
const _NAMES: PackedStringArray = [
	"exists",
	"attr",
	"role",
	"quest",
	"stage",
	"seen",
]


func test_each_name_warns_once_at_the_call() -> void:
	var calls := {
		"exists": "exists(keeper)",
		"attr": "attr(keeper, mood)",
		"role": "role(keeper)",
		"quest": "quest(gate)",
		"stage": "stage(gate)",
		"seen": "seen(note)",
	}
	for name in _NAMES:
		var text := String(calls[name])
		var row := _compile(text, 4, 2, name == "exists" or name == "seen")
		assert_eq(row.warnings.size(), 1, text)
		assert_eq(row.errors.size(), 0, text)
		var item: WyrdDiagnostic = row.warnings[0]
		assert_eq(item.code, _CODE, text)
		assert_eq(item.severity, WyrdDiagnostic.SEVERITY_WARNING, text)
		assert_eq(item.message, "\"%s\" has no reader in Wyrd 1.0.x, so this call always returns false" % name, text)
		assert_eq(item.line, 4, text)
		assert_eq(item.col, 2, text)
		_call_at(row.compiled, name)


func test_several_calls_warn_once_each() -> void:
	var text := "exists(keeper) and seen(note) and exists(other)"
	var row := _compile(text, 6, 1, true)
	assert_eq(row.errors.size(), 0, str(row.errors))
	assert_eq(row.warnings.size(), 3)
	var sites: Array = [
		{"name": "exists", "col": 1},
		{"name": "seen", "col": 20},
		{"name": "exists", "col": 35},
	]
	for i in sites.size():
		var item: WyrdDiagnostic = row.warnings[i]
		var site: Dictionary = sites[i]
		assert_eq(item.code, _CODE)
		assert_eq(item.severity, WyrdDiagnostic.SEVERITY_WARNING)
		assert_eq(item.line, 6)
		assert_eq(item.col, int(site["col"]))
		assert_eq(item.message, "\"%s\" has no reader in Wyrd 1.0.x, so this call always returns false" % String(site["name"]))


func test_has_tag_and_count_do_not_warn() -> void:
	var tagged := _compile("has_tag(keeper, mark)", 1, 1, true)
	var counted := _compile("count(keeper, mark)", 1, 1, false)
	assert_eq(tagged.warnings.size(), 0, str(tagged.codes))
	assert_eq(tagged.errors.size(), 0, str(tagged.codes))
	assert_eq(counted.warnings.size(), 0, str(counted.codes))
	assert_eq(counted.errors.size(), 0, str(counted.codes))


func test_unknown_name_is_only_an_error() -> void:
	var row := _compile("frob(keeper)", 3, 1, true)
	assert_eq(row.warnings.size(), 0)
	assert_eq(row.codes, ["E_UNKNOWN_FUNCTION"])


func test_call_stays_and_evaluates_false() -> void:
	var calls := {
		"exists": "exists(keeper)",
		"attr": "attr(keeper, mood)",
		"role": "role(keeper)",
		"quest": "quest(gate)",
		"stage": "stage(gate)",
		"seen": "seen(note)",
	}
	var runtime := WyrdRuntime.new()
	var eval := WyrdRpnEval.new()
	for name in _NAMES:
		var row := _compile(String(calls[name]), 1, 1, name == "exists" or name == "seen")
		assert_eq(row.errors.size(), 0, name)
		var ops := "\n".join(WyrdOpcodes.disasm(row.compiled.code, row.compiled.consts))
		assert_true(ops.contains("CALL \"%s\"" % name), ops)
		assert_eq(eval.eval(row.compiled, {}, runtime.function_table()), false, name)
	assert_engine_error_count(0)
	assert_push_warning_count(0)


func test_load_report_stays_ok() -> void:
	var runtime := WyrdRuntime.new()
	var manifest := WyrdContentManifest.new()
	manifest.pack_id = &"sample"
	manifest.language_version = 1
	manifest.files = PackedStringArray([_FIXTURE])
	var report := runtime.load_content(manifest)
	assert_true(report.ok, report.diagnostics.format())
	assert_eq(report.error_count(), 0)
	var count := 0
	for item in report.diagnostics.items:
		if item.code == _CODE:
			count += 1
			assert_eq(item.severity, WyrdDiagnostic.SEVERITY_WARNING)
	assert_eq(count, 3)
	assert_engine_error_count(0)


func test_warning_in_wait_storylet_and_prose() -> void:
	var diagnostics := WyrdDiagnostics.new()
	WyrdPack.compile(PackedStringArray([_FIXTURE]), "sample", 1, null, diagnostics, _FIXTURE, true)
	assert_false(diagnostics.has_errors(), diagnostics.format())
	var found := {}
	for item in diagnostics.items:
		if item.code != _CODE:
			continue
		assert_eq(item.severity, WyrdDiagnostic.SEVERITY_WARNING)
		var line := _source_line(item.line)
		var name := line.substr(item.col - 1).get_slice("(", 0)
		found[name] = line
		assert_eq(item.message, "\"%s\" has no reader in Wyrd 1.0.x, so this call always returns false" % name)
	assert_true(String(found["exists"]).contains("waits_until"))
	assert_true(String(found["seen"]).contains("when:"))
	assert_true(String(found["role"]).contains("{role("))
	assert_eq(found.size(), 3)


func test_no_reader_list_matches_signatures_minus_readers() -> void:
	var ctx := WyrdConditionCtx.new()
	ctx.bind(WyrdRuntime.new())
	var readers := {}
	for key in ctx._builtins.keys():
		readers[String(key)] = true
	var missing: Array = []
	for spec in WyrdSignatures._BUILTINS:
		var name := String(spec).get_slice("(", 0)
		if not readers.has(name):
			missing.append(name)
	var listed: Array = []
	for name in WyrdSignatures.NO_READER:
		listed.append(String(name))
	missing.sort()
	listed.sort()
	assert_eq(listed, missing)


func test_check_exits_zero_and_strict_exits_one() -> void:
	var plain: Dictionary = WyrdCli.execute(PackedStringArray(["check", _FIXTURE]))
	assert_eq(int(plain["exit_code"]), 0, str(plain["output"]))
	assert_true(str(plain["output"]).contains("warning[W_BUILTIN_NO_READER]"), str(plain["output"]))
	assert_false(str(plain["output"]).contains("error["), str(plain["output"]))
	var strict: Dictionary = WyrdCli.execute(PackedStringArray(["check", "--strict", _FIXTURE]))
	assert_eq(int(strict["exit_code"]), 1, str(strict["output"]))
	assert_true(str(strict["output"]).contains("warning[W_BUILTIN_NO_READER]"), str(strict["output"]))


func _compile(text: String, line: int, col: int, require_bool: bool) -> Dictionary:
	var diagnostics := WyrdDiagnostics.new()
	var compiled := WyrdCondition.new().compile(
		text,
		WyrdFactSchema.new(),
		diagnostics,
		"sample.wyrd",
		line,
		col,
		WyrdCondition.CONTEXT_STORYLET,
		WyrdCondition.MINUTES_PER_DAY,
		null,
		require_bool
	)
	var warnings: Array[WyrdDiagnostic] = []
	var errors: Array[WyrdDiagnostic] = []
	var codes: Array = []
	for item in diagnostics.items:
		codes.append(String(item.code))
		if item.severity == WyrdDiagnostic.SEVERITY_WARNING:
			warnings.append(item)
		elif item.severity == WyrdDiagnostic.SEVERITY_ERROR:
			errors.append(item)
	return {"codes": codes, "compiled": compiled, "errors": errors, "warnings": warnings}


func _call_at(compiled: WyrdCompiledCondition, name: String) -> String:
	var ops := "\n".join(WyrdOpcodes.disasm(compiled.code, compiled.consts))
	assert_true(ops.contains("CALL \"%s\"" % name), ops)
	return name


func _source_line(line: int) -> String:
	var text := FileAccess.get_file_as_string(_FIXTURE)
	var lines := text.split("\n")
	return lines[line - 1]
