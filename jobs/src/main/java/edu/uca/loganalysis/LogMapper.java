package edu.uca.loganalysis;

import java.io.IOException;

import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Mapper;

/**
 * One mapper for all three jobs. The job type is passed in the config as
 * logjobs.mode and decides what the key is:
 *   urls   -> (url, 1)
 *   hosts  -> (host, 1)
 *   errors -> ("1995-07-01 00\t404", 1), only for status 400 and up
 * The reducer (and combiner) just adds up the 1s.
 */
public class LogMapper extends Mapper<LongWritable, Text, Text, LongWritable> {

    public static final String MODE_KEY = "logjobs.mode";

    private static final LongWritable ONE = new LongWritable(1);
    private final Text outKey = new Text();
    private String mode;

    @Override
    protected void setup(Context context) {
        mode = context.getConfiguration().get(MODE_KEY, "urls");
    }

    @Override
    protected void map(LongWritable offset, Text value, Context context)
            throws IOException, InterruptedException {
        LogLine line = LogLine.parse(value.toString());
        if (line == null) {
            context.getCounter(LogCounters.MALFORMED_LINES).increment(1);
            return;
        }
        context.getCounter(LogCounters.PARSED_LINES).increment(1);

        switch (mode) {
            case "urls":
                if (line.url == null) {
                    context.getCounter(LogCounters.NO_URL).increment(1);
                    return;
                }
                outKey.set(line.url);
                break;
            case "hosts":
                outKey.set(line.host);
                break;
            case "errors":
                if (line.status < 400) {
                    return;
                }
                outKey.set(line.hour + "\t" + line.status);
                break;
            default:
                throw new IllegalArgumentException("Unknown mode: " + mode);
        }
        context.write(outKey, ONE);
    }
}
