#!/usr/bin/env bash
set -euo pipefail

(($# > 0)) || exit 0

LC_ALL=C gawk --assign=q="'" '
BEGIN {
	split("b2sum base32 base64 basename basenc cat chgrp chmod chown chroot cksum comm cp csplit cut date dd df dir dircolors dirname du echo env expand expr factor false fmt fold groups head hostid id install join link ln logname ls md5sum mkdir mkfifo mknod mktemp mv nice nl nohup nproc numfmt od paste pathchk pinky pr printenv printf ptx pwd readlink realpath rm rmdir seq sha1sum sha224sum sha256sum sha384sum sha512sum shred shuf sleep sort split stat stdbuf stty sum sync tac tail tee test timeout touch tr true truncate tsort tty uname unexpand uniq unlink users vdir wc who whoami yes sed awk", plain, " ")
	for (i in plain) gnu_name[plain[i]] = "g" plain[i]

	split("echo false printf pwd test true", list, " ")
	for (i in list) delete gnu_name[list[i]]

	split("! { } if then else elif do while until", list, " ")
	for (i in list) keyword[list[i]] = 1

	split("builtin command env exec genv gnice gnohup nice nohup sudo time xargs", list, " ")
	for (i in list) wrapper[list[i]] = 1

	status = 0
}

FNR == 1 {
	top = 1
	kind[top] = "code"
	depth[top] = 0
	reset_command()
	squote = ansi = continued = 0
	case_level = case_pending = patterns = 0
	heredoc = pending = ""
}

function reset_command() {
	word = ""
	expect = 1
	wrapped = lookup = skip = array = 0
}

function push(new_kind) {
	top++
	kind[top] = new_kind
	depth[top] = (new_kind == "subst") ? 1 : 0
	if (new_kind == "quote") return

	saved_word[top] = word
	saved_line[top] = word_line
	saved_expect[top] = expect
	saved_wrapped[top] = wrapped
	saved_lookup[top] = lookup
	saved_skip[top] = skip
	saved_array[top] = array
	reset_command()
}

function pop() {
	top--
	if (kind[top + 1] == "quote") return

	word = saved_word[top + 1]
	word_line = saved_line[top + 1]
	expect = saved_expect[top + 1]
	wrapped = saved_wrapped[top + 1]
	lookup = saved_lookup[top + 1]
	skip = saved_skip[top + 1]
	array = saved_array[top + 1]
	add("Q")
}

function add(c) {
	if (word == "") word_line = FNR
	word = word c
}

function end_word(terminator,    name) {
	if (word == "") return

	if (patterns) {
		if (word == "esac") {
			case_level--
			patterns = 0
		}
		word = ""
		return
	}

	if (case_pending && word == "in") {
		case_pending = 0
		case_level++
		patterns = 1
		word = ""
		return
	}

	if (skip || (terminator ~ /[<>]/ && word ~ /^[0-9]+$/)) {
		skip = 0
	} else if (expect && !array) {
		if (word ~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/) {
		} else if (wrapped && word ~ /^-/) {
			if (lookup && (word == "-v" || word == "-V")) expect = 0
		} else if (word in keyword) {
		} else if (word == "case") {
			case_pending = 1
			expect = 0
		} else if (word == "esac" && case_level > 0) {
			case_level--
			expect = 0
		} else if (word in wrapper) {
			if (word in gnu_name) {
				printf "%s:%d: %s is a plain name; call %s instead\n", FILENAME, word_line, word, gnu_name[word]
				status = 1
			}
			wrapped = 1
			lookup = (word == "command")
		} else {
			name = word
			sub(/.*\//, "", name)
			if ((name in gnu_name) && !(terminator == ")" && depth[top] == 0)) {
				printf "%s:%d: %s is a plain name; call %s instead\n", FILENAME, word_line, name, gnu_name[name]
				status = 1
			}
			expect = 0
		}
	}

	word = ""
}

function command_starts() {
	expect = 1
	wrapped = lookup = skip = 0
}

function code(c, next_c, line, n) {
	if (c == "\\") {
		if (pos == n) {
			end_word(c)
			continued = 1
			pos++
		} else {
			add(next_c)
			pos += 2
		}
	} else if (c == q) {
		squote = 1
		pos++
	} else if (c == "$" && next_c == q) {
		ansi = 1
		pos += 2
	} else if (c == "\"") {
		push("quote")
		pos++
	} else if (c == "$" && next_c == "(") {
		push("subst")
		pos += 2
	} else if (c == "`") {
		if (kind[top] == "backtick") {
			end_word(c)
			pop()
		} else {
			push("backtick")
		}
		pos++
	} else if (c == "#" && word == "") {
		pos = n + 1
	} else if (c == " " || c == "\t") {
		end_word(c)
		pos++
	} else if (c == "&" && next_c == ">") {
		end_word(c)
		pos++
	} else if (c == ";" && (next_c == ";" || next_c == "&") && case_level > 0) {
		end_word(c)
		command_starts()
		patterns = 1
		pos += 2
		if (substr(line, pos, 1) == "&") pos++
	} else if (c ~ /[;&|]/) {
		end_word(c)
		command_starts()
		pos++
	} else if (c == "(") {
		if (patterns) {
			end_word(c)
			pos++
		} else if (word ~ /^[A-Za-z_][A-Za-z0-9_]*\+?=$/) {
			end_word(c)
			array = 1
			pos++
		} else if (word != "" && next_c == ")") {
			word = ""
			command_starts()
			pos += 2
		} else {
			end_word(c)
			depth[top]++
			command_starts()
			pos++
		}
	} else if (c == ")") {
		end_word(c)
		if (array) {
			array = 0
		} else if (patterns) {
			patterns = 0
			command_starts()
		} else if (depth[top] == 0) {
			command_starts()
		} else if (--depth[top] == 0 && kind[top] == "subst") {
			pop()
		}
		pos++
	} else if (c == "<" || c == ">") {
		end_word(c)
		if (next_c == "(") {
			push("subst")
			pos += 2
		} else if (c == "<" && next_c == "<" && substr(line, pos + 2, 1) != "<") {
			heredoc_start(line, n)
		} else {
			pos++
			while (substr(line, pos, 1) ~ /[<>&|]/) pos++
			skip = 1
		}
	} else {
		add(c)
		pos++
	}
}

function heredoc_start(line, n,    delimiter, c) {
	pos += 2
	pending_strip = (substr(line, pos, 1) == "-")
	if (pending_strip) pos++
	while (substr(line, pos, 1) ~ /[ \t]/) pos++
	delimiter = ""
	while (pos <= n) {
		c = substr(line, pos, 1)
		if (c ~ /[ \t;&|()<>]/) break
		if (c != q && c != "\"" && c != "\\") delimiter = delimiter c
		pos++
	}
	pending = delimiter
}

{
	if (heredoc != "") {
		line = $0
		if (heredoc_strip) sub(/^\t+/, "", line)
		if (line == heredoc) heredoc = ""
		next
	}

	line = $0
	n = length(line)
	pos = 1
	continued = 0

	while (pos <= n) {
		c = substr(line, pos, 1)
		next_c = substr(line, pos + 1, 1)

		if (squote) {
			if (c == q) squote = 0
			else add(c)
			pos++
		} else if (ansi) {
			if (c == "\\") {
				add(next_c)
				pos += 2
			} else {
				if (c == q) ansi = 0
				else add(c)
				pos++
			}
		} else if (kind[top] == "quote") {
			if (c == "\\") {
				add(next_c)
				pos += 2
			} else if (c == "\"") {
				pop()
				pos++
			} else if (c == "$" && next_c == "(") {
				push("subst")
				pos += 2
			} else if (c == "`") {
				push("backtick")
				pos++
			} else {
				add(c)
				pos++
			}
		} else {
			code(c, next_c, line, n)
		}
	}

	if (!squote && !ansi && kind[top] != "quote" && !continued) {
		end_word("\n")
		if (!array) command_starts()
	}

	if (pending != "") {
		heredoc = pending
		heredoc_strip = pending_strip
		pending = ""
	}
}

END { exit status }
' "$@"
