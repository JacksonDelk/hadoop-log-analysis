package edu.uca.loganalysis;

import org.apache.hadoop.conf.Configuration;
import org.apache.hadoop.conf.Configured;
import org.apache.hadoop.fs.FileSystem;
import org.apache.hadoop.fs.Path;
import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Job;
import org.apache.hadoop.mapreduce.lib.input.FileInputFormat;
import org.apache.hadoop.mapreduce.lib.output.FileOutputFormat;
import org.apache.hadoop.mapreduce.lib.reduce.LongSumReducer;
import org.apache.hadoop.util.Tool;
import org.apache.hadoop.util.ToolRunner;

/**
 * Usage:
 *   hadoop jar logjobs.jar [-D key=value ...] <urls|hosts|errors> <input> <output>
 *
 * Examples:
 *   hadoop jar /jobs/logjobs.jar urls /logs/1g /out/urls
 *   hadoop jar /jobs/logjobs.jar -D mapreduce.job.reduces=3 errors /logs/1g /out/errors
 *
 * Output is tab separated, one file per reducer (part-r-00000, ...).
 * Deletes <output> first if it already exists so the benchmark can rerun.
 */
public class LogJobs extends Configured implements Tool {

    @Override
    public int run(String[] args) throws Exception {
        if (args.length != 3) {
            System.err.println("Usage: hadoop jar logjobs.jar [-D k=v] <urls|hosts|errors> <input> <output>");
            return 2;
        }
        String mode = args[0];
        if (!mode.equals("urls") && !mode.equals("hosts") && !mode.equals("errors")) {
            System.err.println("Mode has to be urls, hosts or errors, got: " + mode);
            return 2;
        }
        Path input = new Path(args[1]);
        Path output = new Path(args[2]);

        Configuration conf = getConf();
        conf.set(LogMapper.MODE_KEY, mode);

        FileSystem fs = output.getFileSystem(conf);
        if (fs.exists(output)) {
            fs.delete(output, true);
        }

        Job job = Job.getInstance(conf, "log-" + mode + " " + input.getName());
        job.setJarByClass(LogJobs.class);

        job.setMapperClass(LogMapper.class);
        // Combiner adds up counts on the map side before the shuffle, so a map
        // task sends ("/index.html", 5000) once instead of 5000 separate 1s
        job.setCombinerClass(LongSumReducer.class);
        job.setReducerClass(LongSumReducer.class);

        job.setOutputKeyClass(Text.class);
        job.setOutputValueClass(LongWritable.class);

        FileInputFormat.addInputPath(job, input);
        FileOutputFormat.setOutputPath(job, output);

        long start = System.nanoTime();
        boolean ok = job.waitForCompletion(true);
        double seconds = (System.nanoTime() - start) / 1e9;

        // One easy to grep line for the benchmark scripts
        System.out.printf("LOGJOBS_RESULT mode=%s ok=%s seconds=%.3f job_id=%s%n",
                mode, ok, seconds, job.getJobID());
        return ok ? 0 : 1;
    }

    public static void main(String[] args) throws Exception {
        System.exit(ToolRunner.run(new Configuration(), new LogJobs(), args));
    }
}
