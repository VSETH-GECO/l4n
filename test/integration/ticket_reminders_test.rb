require 'test_helper'

# Users see banners for what's still missing before their tickets can be
# checked in: assigning bought tickets and picking a seat.
class TicketRemindersTest < ActionDispatch::IntegrationTest
  include ::TestDataFactory
  include Devise::Test::IntegrationHelpers

  setup do
    ::Operations::Admin::FeatureFlag::Reinitialize.run
    ::FeatureFlag.find_each { |flag| flag.update(enabled: true) }

    @user = create_user
    @user.confirm
    sign_in @user

    @lan_party = create_lan_party(active: true)
    @seat_category = ::SeatCategory.create!(name: 'Category', color: 'yellow', lan_party: @lan_party)
    @ticket = ::Ticket.create!(lan_party: @lan_party, seat_category: @seat_category, assignee: @user, status: :assigned)
  end

  def test_shown_for_assigned_ticket_without_seat
    get '/'

    assert_response :success
    assert_select '.seat-reminder', count: 1
    assert_select ".seat-reminder a[href='#{lan_seatmap_path(@lan_party)}']"
  end

  def test_lan_party_name_bold_and_escaped
    @lan_party.update!(name: '<i>Party</i>')
    create_unassigned_ticket

    get '/'

    assert_select '.seat-reminder strong', text: '<i>Party</i>'
    assert_select '.unassigned-ticket-reminder strong', text: '<i>Party</i>'
    assert_select '.ticket-reminder i', text: 'Party', count: 0
  end

  def test_hidden_once_seat_taken
    ::Seat.create!(seat_map: @lan_party.seat_map, seat_category: @seat_category, ticket: @ticket)

    get '/'

    assert_select '.seat-reminder', count: 0
  end

  def test_hidden_when_seatmap_disabled
    @lan_party.update!(seatmap_enabled: false)

    get '/'

    assert_select '.seat-reminder', count: 0
  end

  def test_hidden_when_lan_party_inactive
    @lan_party.update!(active: false)

    get '/'

    assert_select '.seat-reminder', count: 0
  end

  def test_hidden_when_lan_party_over
    @lan_party.update!(event_start: 3.days.ago, event_end: 1.day.ago)

    get '/'

    assert_select '.seat-reminder', count: 0
  end

  def test_hidden_when_checked_in
    @ticket.update!(status: :checked_in)

    get '/'

    assert_select '.seat-reminder', count: 0
  end

  def test_hidden_on_seatmap
    get lan_seatmap_path(@lan_party)

    assert_response :success
    assert_select '.seat-reminder', count: 0
  end

  def test_hidden_when_signed_out
    sign_out @user

    get '/'

    assert_select '.seat-reminder', count: 0
  end

  # == Unassigned tickets ==========================================================

  def test_unassigned_shown_for_bought_unassigned_ticket
    create_unassigned_ticket

    get '/'

    assert_response :success
    assert_select '.unassigned-ticket-reminder', count: 1
    assert_select ".unassigned-ticket-reminder a[href='#{lan_tickets_path(@lan_party)}']"
  end

  def test_unassigned_shown_on_seatmap
    create_unassigned_ticket

    get lan_seatmap_path(@lan_party)

    assert_response :success
    assert_select '.unassigned-ticket-reminder', count: 1
  end

  def test_unassigned_shown_without_seatmap
    create_unassigned_ticket
    @lan_party.update!(seatmap_enabled: false)

    get '/'

    assert_select '.unassigned-ticket-reminder', count: 1
  end

  def test_unassigned_hidden_on_tickets_page
    create_unassigned_ticket

    get lan_tickets_path(@lan_party)

    assert_response :success
    assert_select '.unassigned-ticket-reminder', count: 0
  end

  def test_unassigned_hidden_when_all_assigned
    get '/'

    assert_select '.unassigned-ticket-reminder', count: 0
  end

  def test_unassigned_hidden_for_tickets_bought_by_others
    other_order = create_order(create_user, 'completed')
    ::Ticket.create!(lan_party: @lan_party, seat_category: @seat_category, order: other_order, status: :created)

    get '/'

    assert_select '.unassigned-ticket-reminder', count: 0
  end

  def test_unassigned_hidden_when_lan_party_over
    create_unassigned_ticket
    @lan_party.update!(event_start: 3.days.ago, event_end: 1.day.ago)

    get '/'

    assert_select '.unassigned-ticket-reminder', count: 0
  end

  private

  def create_unassigned_ticket
    order = create_order(@user, 'completed')
    ::Ticket.create!(lan_party: @lan_party, seat_category: @seat_category, order: order, status: :created)
  end
end
