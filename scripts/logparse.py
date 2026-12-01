"""
Python copy of jobs/src/main/java/edu/uca/loganalysis/LogLine.java.

Same rules, same edge cases, so the baseline and Hadoop give the exact same
counts. If one changes the other has to change too.
"""
import re

MONTHS = {m: i + 1 for i, m in enumerate(
    ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
     "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"])}

# Java's \s is only these 6 characters, Python's \s is more than that
JAVA_WS = re.compile(r"[ \t\n\x0b\f\r]+")
# Java's String.trim() removes every char <= ' '
JAVA_TRIM = "".join(chr(i) for i in range(33))
DIGITS = set("0123456789")


def _all_digits(s):
    return len(s) > 0 and all(c in DIGITS for c in s)


def parse_hour(ts):
    """'01/Jul/1995:00:00:01 -0400' -> '1995-07-01 00'"""
    if len(ts) < 14 or ts[2] != "/" or ts[6] != "/" or ts[11] != ":":
        return None
    day, mon, year, hr = ts[0:2], ts[3:6], ts[7:11], ts[12:14]
    if not (_all_digits(day) and _all_digits(year) and _all_digits(hr)):
        return None
    month = MONTHS.get(mon)
    if month is None:
        return None
    return f"{year}-{month:02d}-{day} {hr}"


def parse(line):
    """Returns (host, url_or_None, status, hour) or None if malformed."""
    first_space = line.find(" ")
    if first_space <= 0:
        return None
    host = line[:first_space]

    ts_start = line.find("[", first_space)
    if ts_start < 0:
        return None
    ts_end = line.find("]", ts_start)
    if ts_end < 0:
        return None
    hour = parse_hour(line[ts_start + 1:ts_end])
    if hour is None:
        return None

    req_start = line.find('"', ts_end)
    req_end = line.rfind('"')
    if req_start < 0 or req_end <= req_start:
        return None

    tail = JAVA_WS.split(line[req_end + 1:].strip(JAVA_TRIM))
    if len(tail) != 2:
        return None
    if len(tail[0]) != 3 or not _all_digits(tail[0]):
        return None
    status = int(tail[0])

    url = None
    request = line[req_start + 1:req_end].strip(JAVA_TRIM)
    if request:
        parts = JAVA_WS.split(request)
        if len(parts) >= 2:
            url = parts[1]

    return host, url, status, hour


def read_lines(path):
    """
    Yields lines the same way Hadoop's TextInputFormat splits them: on \\n,
    \\r\\n or a lone \\r, decoded as UTF-8 with bad bytes replaced. Reads .gz too.
    """
    import gzip
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rb") as f:
        for raw in f:
            if raw.endswith(b"\n"):
                raw = raw[:-1]
            pieces = raw.split(b"\r")
            # "abc\r\n" is one line to Hadoop, not "abc" plus an empty line
            if len(pieces) > 1 and raw.endswith(b"\r"):
                pieces.pop()
            for piece in pieces:
                yield piece.decode("utf-8", errors="replace")
