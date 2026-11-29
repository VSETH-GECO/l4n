module Queries::LanParty
  # Lan parties for which the user bought tickets that aren't assigned to
  # anyone yet, as long as the lan party is active and isn't over yet.
  class FetchWithUnassignedTicketForUser < Inquery::Query
    schema3 do
      obj! :user, classes: [User]
    end

    def call
      unassigned_tickets = ::Ticket.created.joins(:order).where(order: { user: osparams.user })

      ::LanParty.active_and_not_over
                .where(id: unassigned_tickets.select(:lan_party_id))
                .order(sort: :asc)
    end
  end
end
