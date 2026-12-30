## The marks in the game's texts that stand for a choice of words:
## |5male:female; by the hero; |4one:many; or |4one:few:many; by the number before it; |3-N(word), the word in its
## N-th case by the locale's own table (Locale\<locale>\declension.txt: word, number, form; German and Russian have
## one, only Russian texts ask for it).
## Ours: which numbers take which form (the languages' own rules; the files give only the forms), and the last form
## where no number stands before the mark.
extends RefCounted

static var game: Object = null
static var locale := "enUS"
static var female := false
static var cases := {}      # "word|n" -> its form
static var cases_of := ""   # the locale they are of


static func resolve(text: String, is_female := female) -> String:
	return "" if text.is_empty() else (counted(gendered(text, is_female)) if text.contains("|") else text)


static func gendered(text: String, is_female := female) -> String:
	return _chosen(text, "|5", func(_before: String, forms: PackedStringArray) -> int: return 1 if is_female else 0)


static func counted(text: String) -> String:
	return _declined(_chosen(text, "|4", func(before: String, forms: PackedStringArray) -> int: return _by_number(before, forms.size())))


static func _chosen(text: String, mark: String, pick: Callable) -> String:
	var at := text.find(mark)
	while at >= 0:
		var end := text.find(";", at)
		if end < 0:
			break
		var forms := text.substr(at + 2, end - at - 2).split(":")
		if forms.size() < 2:
			at = text.find(mark, at + 2)
			continue
		var word := forms[clampi(int(pick.call(text.left(at), forms)), 0, forms.size() - 1)]
		if text.left(at).ends_with(" "):
			word = word.lstrip(" ")
		text = text.left(at) + word + text.substr(end + 1)
		at = text.find(mark, at + word.length())
	return text


static func _by_number(before: String, forms: int) -> int:
	var bare := RegEx.create_from_string("\\[[^\\]]*\\]|\\{[^}]*\\}").sub(before, "", true)
	var found := RegEx.create_from_string("([0-9][0-9.,\\x{00A0}]*)[^0-9]*$").search(bare)
	if found == null:
		return forms - 1
	var said := found.get_string(1).rstrip(".,")
	if RegEx.create_from_string("[.,][0-9]{1,2}$").search(said) != null:
		return 0 if locale == "frFR" and said.to_int() < 2 else 1  # a part of one: "1,5 sekundy"
	var n := int(RegEx.create_from_string("[^0-9]").sub(said, "", true).right(9))
	return form_of(n, forms, locale)


## Which of a word's forms goes with `n`.
static func form_of(n: int, forms: int, by: String) -> int:
	if by == "ruRU":
		if n % 10 == 1 and n % 100 != 11:
			return 0
	elif n == 1 or n == 0 and by == "frFR":
		return 0
	if forms > 2:
		return 1 if n % 10 in [2, 3, 4] and not n % 100 in [12, 13, 14] else 2
	return 1


static func _declined(text: String) -> String:
	if not text.contains("|3-"):
		return text
	if cases_of != locale and (game != null or cases_of.is_empty()):
		cases_of = locale
		cases = {}
		var file := "Data_D3\\Locale\\%s\\declension.txt" % locale
		if game != null and bool(game.call("has", file)):
			cases = read_cases((game.call("read", file) as PackedByteArray).get_string_from_utf8())
	var out := ""
	var at := 0
	for m: RegExMatch in RegEx.create_from_string("\\|3-([0-9]+)\\(+([^()]*)\\)").search_all(text):
		var word := m.get_string(2)
		out += text.substr(at, m.get_start() - at) + String(cases.get(word + "|" + m.get_string(1), word))
		at = m.get_end()
	return out + text.substr(at)


static func read_cases(table: String) -> Dictionary:
	var out := {}
	for line in table.split("\n"):
		var parts := line.strip_edges().split("\t")
		if parts.size() == 3:
			out[parts[0] + "|" + parts[1]] = parts[2]
	return out
