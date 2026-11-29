module Operations::Admin::Event
  class Create < RailsOps::Operation::Model::Create
    schema do
      opt :event do
        opt :title
        opt :published
        opt :description
        opt :event_dates_attributes
        opt :discord_guild_id
        opt :discord_description
        opt :banner
      end
    end

    model ::Event

    def perform
      super
      ::DiscordSyncJob.enqueue_for(model.id)
    end
  end
end
