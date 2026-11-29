module Operations::Admin::Event
  class Update < RailsOps::Operation::Model::Update
    schema do
      req :id
      opt :event do
        opt :title
        opt :published
        opt :description
        opt :event_dates_attributes
        opt :discord_guild_id
        opt :discord_description
      end
    end

    model ::Event

    def perform
      super
      ::DiscordSyncJob.enqueue_for(model.id)
    end
  end
end
