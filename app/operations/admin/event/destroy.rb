module Operations::Admin::Event
  class Destroy < RailsOps::Operation::Model::Destroy
    schema do
      req :id
    end

    model ::Event

    # The event dates are gone now, the sync deletes their events on Discord
    def perform
      super
      ::DiscordSyncJob.enqueue_for(model.id)
    end
  end
end
