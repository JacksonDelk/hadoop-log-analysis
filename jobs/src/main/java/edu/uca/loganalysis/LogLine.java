package edu.uca.loganalysis;

/**
 * Parses one line of a Common Log Format access log (what the NASA logs use):
 *
 *   199.72.81.55 - - [01/Jul/1995:00:00:01 -0400] "GET /history/apollo/ HTTP/1.0" 200 6245
 *
 * scripts/baseline.py parses lines with the exact same rules. If you change
 * anything here, change it there too or the outputs won't match.
 *
 * Rules:
 *  - host = everything before the first space
 *  - timestamp = between the first '[' and the first ']' after it
 *  - request = between the first '"' after the ']' and the last '"' on the line
 *  - after the last '"' there have to be 2 fields: a 3 digit status and bytes
 *  - url = 2nd word of the request. Some NASA lines have junk requests like
 *    "GET" with nothing after it, those lines still count for host/status
 *    but url is null.
 * Anything that breaks the rules above returns null (counted as malformed).
 */
public final class LogLine {

    private static final String[] MONTHS = {
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    };

    public final String host;
    public final String url;    // null if the request had no url
    public final int status;
    public final String hour;   // "1995-07-01 00"

    private LogLine(String host, String url, int status, String hour) {
        this.host = host;
        this.url = url;
        this.status = status;
        this.hour = hour;
    }

    public static LogLine parse(String line) {
        if (line == null) {
            return null;
        }

        int firstSpace = line.indexOf(' ');
        if (firstSpace <= 0) {
            return null;
        }
        String host = line.substring(0, firstSpace);

        int tsStart = line.indexOf('[', firstSpace);
        int tsEnd = tsStart < 0 ? -1 : line.indexOf(']', tsStart);
        if (tsStart < 0 || tsEnd < 0) {
            return null;
        }
        String hour = parseHour(line.substring(tsStart + 1, tsEnd));
        if (hour == null) {
            return null;
        }

        int reqStart = line.indexOf('"', tsEnd);
        int reqEnd = line.lastIndexOf('"');
        if (reqStart < 0 || reqEnd <= reqStart) {
            return null;
        }

        // status and bytes come after the closing quote
        String[] tail = line.substring(reqEnd + 1).trim().split("\\s+");
        if (tail.length != 2) {
            return null;
        }
        int status = parseStatus(tail[0]);
        if (status < 0) {
            return null;
        }

        String url = null;
        String request = line.substring(reqStart + 1, reqEnd).trim();
        if (!request.isEmpty()) {
            String[] parts = request.split("\\s+");
            if (parts.length >= 2) {
                url = parts[1];
            }
        }

        return new LogLine(host, url, status, hour);
    }

    /** "01/Jul/1995:00:00:01 -0400" -> "1995-07-01 00". Time zone is ignored. */
    static String parseHour(String ts) {
        // dd/Mon/yyyy:HH is the first 14 characters
        if (ts.length() < 14 || ts.charAt(2) != '/' || ts.charAt(6) != '/' || ts.charAt(11) != ':') {
            return null;
        }
        String day = ts.substring(0, 2);
        String mon = ts.substring(3, 6);
        String year = ts.substring(7, 11);
        String hr = ts.substring(12, 14);
        if (!allDigits(day) || !allDigits(year) || !allDigits(hr)) {
            return null;
        }
        int month = -1;
        for (int i = 0; i < MONTHS.length; i++) {
            if (MONTHS[i].equals(mon)) {
                month = i + 1;
                break;
            }
        }
        if (month < 0) {
            return null;
        }
        return year + "-" + (month < 10 ? "0" : "") + month + "-" + day + " " + hr;
    }

    static int parseStatus(String s) {
        if (s.length() != 3 || !allDigits(s)) {
            return -1;
        }
        return Integer.parseInt(s);
    }

    private static boolean allDigits(String s) {
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c < '0' || c > '9') {
                return false;
            }
        }
        return !s.isEmpty();
    }
}
