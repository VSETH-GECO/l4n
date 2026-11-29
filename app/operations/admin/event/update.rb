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
        opt :banner
        opt :remove_banner
      end
    end

    model ::Event do
      attribute :remove_banner, :boolean
    end

    def perform
      super

      # A newly uploaded banner replaces the old one anyway
      model.banner.purge if model.remove_banner && model.banner.attached? && osparams.event[:banner].blank?

      ::DiscordSyncJob.enqueue_for(model.id)
    end
  end
end
