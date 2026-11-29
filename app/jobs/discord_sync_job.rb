# Syncs events to Discord in the background. Production uses the in-process
# async adapter, so jobs can get lost on restart; the cron job in
# config/schedule.rb runs a full sync periodically to catch up.
class DiscordSyncJob < ApplicationJob
  queue_as :default

  # Enqueues a sync of the given event once the current transaction commits.
  def self.enqueue_for(event_id)
    return unless Services::Discord::Client.configured?

    ActiveRecord.after_all_transactions_commit { perform_later(event_id) }
  end

  def perform(event_id = nil)
    Operations::Discord::SyncEvents.run!(event_id: event_id)
  end
end
