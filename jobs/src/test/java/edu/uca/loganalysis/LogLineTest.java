package edu.uca.loganalysis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;

import org.junit.jupiter.api.Test;

class LogLineTest {

    @Test
    void normalLine() {
        LogLine l = LogLine.parse(
            "199.72.81.55 - - [01/Jul/1995:00:00:01 -0400] \"GET /history/apollo/ HTTP/1.0\" 200 6245");
        assertNotNull(l);
        assertEquals("199.72.81.55", l.host);
        assertEquals("/history/apollo/", l.url);
        assertEquals(200, l.status);
        assertEquals("1995-07-01 00", l.hour);
    }

    @Test
    void bytesDashStillParses() {
        // 304s and 404s in the NASA logs have "-" for bytes
        LogLine l = LogLine.parse(
            "burger.letters.com - - [01/Jul/1995:00:00:12 -0400] \"GET /shuttle/countdown/video/livevideo.gif HTTP/1.0\" 304 0");
        assertNotNull(l);
        LogLine dash = LogLine.parse(
            "host1 - - [03/Aug/1995:14:59:59 -0400] \"GET /missing.html HTTP/1.0\" 404 -");
        assertNotNull(dash);
        assertEquals(404, dash.status);
        assertEquals("1995-08-03 14", dash.hour);
    }

    @Test
    void requestWithoutProtocol() {
        // HTTP/0.9 style, no protocol at the end. url is still the 2nd word.
        LogLine l = LogLine.parse("host1 - - [01/Jul/1995:10:00:00 -0400] \"GET /index.html\" 200 100");
        assertNotNull(l);
        assertEquals("/index.html", l.url);
    }

    @Test
    void requestWithOnlyMethodHasNoUrl() {
        LogLine l = LogLine.parse("host1 - - [01/Jul/1995:10:00:00 -0400] \"GET\" 400 -");
        assertNotNull(l);
        assertNull(l.url);
        assertEquals(400, l.status);
    }

    @Test
    void quoteInsideRequestUsesLastQuote() {
        LogLine l = LogLine.parse("host1 - - [01/Jul/1995:10:00:00 -0400] \"GET /a\"b HTTP/1.0\" 200 5");
        assertNotNull(l);
        assertEquals("/a\"b", l.url);
    }

    @Test
    void malformedLinesReturnNull() {
        assertNull(LogLine.parse(""));
        assertNull(LogLine.parse("garbage"));
        assertNull(LogLine.parse("host1 - - 01/Jul/1995:10:00:00 \"GET / HTTP/1.0\" 200 5"));     // no brackets
        assertNull(LogLine.parse("host1 - - [01/Foo/1995:10:00:00 -0400] \"GET / HTTP/1.0\" 200 5")); // bad month
        assertNull(LogLine.parse("host1 - - [01/Jul/1995:10:00:00 -0400] \"GET / HTTP/1.0\" 20 5"));  // bad status
        assertNull(LogLine.parse("host1 - - [01/Jul/1995:10:00:00 -0400] \"GET / HTTP/1.0\" 200"));   // no bytes
        assertNull(LogLine.parse("host1 - - [01/Jul/1995:10:00:00 -0400] GET / HTTP/1.0 200 5"));     // no quotes
    }

    @Test
    void parseHourEdges() {
        assertEquals("1995-12-31 23", LogLine.parseHour("31/Dec/1995:23:59:59 -0400"));
        assertNull(LogLine.parseHour("1/Jul/1995:00:00:00"));
        assertNull(LogLine.parseHour("01/Jul/1995"));
    }
}
