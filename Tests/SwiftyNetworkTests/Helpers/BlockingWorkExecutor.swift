import Foundation

/// Runs each job on a Dispatch thread, outside Swift's cooperative thread pool.
///
/// A test sometimes holds a synchronous closure open until it signals it, for example a decode that
/// waits on a semaphore. A cooperative thread blocked like that waits on another task, which the
/// runtime does not allow: the pool has one thread per core and never grows, so on a small machine
/// the tests running alongside, and the task that would release the wait, get no thread at all.
/// Start the task that will block with `Task(executorPreference: BlockingWorkExecutor.shared)`;
/// the default-actor, nonisolated and `@concurrent` work it calls then runs on a Dispatch thread, and
/// Dispatch adds threads while one is blocked. The preference does not reach a `Task {}` or
/// `Task.detached` started inside that work.
final class BlockingWorkExecutor: TaskExecutor {
    static let shared = BlockingWorkExecutor()

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let executor = asUnownedTaskExecutor()
        DispatchQueue.global().async {
            job.runSynchronously(on: executor)
        }
    }
}
