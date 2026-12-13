# A real race to a unique index, the same way every run, for a write whose validation would otherwise catch the
# duplicate. Another connection inserts the conflicting row and holds its transaction open, so the write's validation
# can't see the row and the write's statement waits on the index. Once PostgreSQL shows that transaction blocking the
# write, it commits and the write gets ActiveRecord::RecordNotUnique. The wait is the proof the write reached the
# index, since a model's validation and its rescue often give the same message. The test must run outside a
# transaction (self.use_transactional_tests = false).
module UniqueRaceHelper
  RACE_TIMEOUT = 5 # seconds

  private
    # racing(insert: -> { user.tags.create!(name: "prayer") }) { tag.rename("Prayer") } returns the block's result.
    def racing(insert:)
      writer = ActiveRecord::Base.lease_connection.select_value("SELECT pg_backend_pid()")
      inserted = Concurrent::Event.new

      # Returns its error rather than raising it, so waiting for it below never hides the write's own error.
      other = Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          ActiveRecord::Base.transaction do
            insert.call
            inserted.set
            wait_until_blocking(connection, writer)
          end
        end
        nil
      rescue => error
        error
      ensure
        inserted.set # A thread that failed first still releases inserted.wait.
      end

      begin
        assert inserted.wait(RACE_TIMEOUT), "the other transaction never inserted its row"
        result = yield
      ensure
        # Even when the write fails, wait for the other transaction to end, so it never runs on into the next test.
        failure = other.value
      end
      raise failure if failure
      result
    end

    # Returns once the writer is waiting on this connection's transaction, without sleeping; raises, rolling back,
    # after RACE_TIMEOUT. pg_blocking_pids reads the lock table live, and names the blocker.
    def wait_until_blocking(connection, writer)
      blocker = connection.select_value("SELECT pg_backend_pid()")
      sql = ActiveRecord::Base.sanitize_sql([ "SELECT ? = ANY(pg_blocking_pids(?))", blocker, writer ])
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + RACE_TIMEOUT
      until connection.select_value(sql)
        raise "the write never waited on the unique index" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      end
    end
end
