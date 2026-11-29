module Queries::LanParty
  # Lan parties for which the user has an assigned ticket without a seat, as
  # long as the lan party is active, has the seatmap enabled and isn't over yet.
  class FetchWithSeatlessTicketForUser < Inquery::Query
    schema3 do
      obj! :user, classes: [User]
    end

    def call
      seatless_tickets = ::Ticket.where(assignee: osparams.user, status: :assigned).where.missing(:seat)

      ::LanParty.active_and_not_over
                .where(seatmap_enabled: true)
                .where(id: seatless_tickets.select(:lan_party_id))
                .order(sort: :asc)
    end
  end
end
