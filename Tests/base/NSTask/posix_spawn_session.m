#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

#if	!defined(_WIN32)
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <unistd.h>

/* posix_spawn() does not run the handlers set by pthread_atfork(), so they
 * tell us which way a task was started.
 */
static int	forks = 0;
static void
forking(void)
{
  forks++;
}

/* Runs a shell script and returns what it wrote, with any white space at
 * either end removed.
 */
static NSString*
output(NSString *script)
{
  NSTask	*task = [[NSTask new] autorelease];
  NSPipe	*pipe = [NSPipe pipe];
  NSData	*data;
  NSString	*s;

  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: [NSArray arrayWithObjects: @"-c", script, nil]];
  [task setStandardOutput: pipe];
  [task launch];
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  s = [[[NSString alloc] initWithData: data
			     encoding: NSUTF8StringEncoding] autorelease];
  return [s stringByTrimmingSpaces];
}

/* Runs a shell script on a pseudo terminal, and returns what it wrote or
 * nil if the end of the output was not seen.
 */
static NSString*
terminalOutput(NSString *script)
{
  NSTask		*task = [[NSTask new] autorelease];
  NSMutableData		*data = [NSMutableData data];
  NSDate		*limit = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  BOOL			ended = NO;
  int			desc;

  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: [NSArray arrayWithObjects: @"-c", script, nil]];
  if (NO == [task usePseudoTerminal])
    {
      return nil;
    }
  desc = [[task standardOutput] fileDescriptor];
  [task launch];
  fcntl(desc, F_SETFL, fcntl(desc, F_GETFL) | O_NONBLOCK);
  while (NO == ended && [limit timeIntervalSinceNow] > 0.0)
    {
      char	buf[256];
      ssize_t	got = read(desc, buf, sizeof(buf));

      if (got > 0)
	{
	  [data appendBytes: buf length: got];
	}
      else if (0 == got || (EAGAIN != errno && EINTR != errno))
	{
	  ended = YES;		/* End of file, or EIO on Linux.  */
	}
      else
	{
	  [NSThread sleepForTimeInterval: 0.02];
	}
    }
  [task waitUntilExit];
  if (NO == ended)
    {
      return nil;
    }
  return [[[[NSString alloc] initWithData: data
    encoding: NSUTF8StringEncoding] autorelease] stringByTrimmingSpaces];
}
#endif

int
main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];

#if	!defined(_WIN32)
  NSString	*s;
  int		high;

  pthread_atfork(forking, 0, 0);
  s = output(@"echo hello");
  PASS_EQUAL(s, @"hello", "a task runs")
#if	defined(__GLIBC__)
#if	(__GLIBC__ > 2 || (__GLIBC__ == 2 && __GLIBC_MINOR__ >= 34))
  PASS(0 == forks, "a task is started without fork()")
#endif
#endif

  /* A descriptor above the first few hundred must not reach the task.
   */
  high = fcntl(1, F_DUPFD, 300);
  if (high >= 300)
    {
      s = output([NSString stringWithFormat:
	@"if test -e /dev/fd/%d; then echo open; else echo closed; fi", high]);
      PASS_EQUAL(s, @"closed", "a high descriptor is closed in the task")
      close(high);
    }

  s = terminalOutput(@"echo hello");
  PASS_EQUAL(s, @"hello", "the output of a task on a terminal ends")
  s = terminalOutput(@"echo hello >/dev/tty");
  PASS_EQUAL(s, @"hello", "the terminal is the controlling one of the task")
#endif
  [arp release];
  return 0;
}
