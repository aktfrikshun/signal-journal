module Notifications
  class InboxQuery
    Result = Struct.new(:notifications, :filters, :counts, keyword_init: true)

    def self.call(filters: {})
      new(filters:).call
    end

    def initialize(filters:)
      @filters = filters.to_h.symbolize_keys
    end

    def call
      scope = SystemNotification.recent
      scope = scope.where(kind: @filters[:kind]) if @filters[:kind].present?
      scope = scope.where(severity: @filters[:severity]) if @filters[:severity].present?
      scope = scope.unread if @filters[:status] == "unread"
      scope = scope.active if @filters[:status].blank? || @filters[:status] == "active"
      scope = scope.where(symbol: @filters[:symbol].to_s.upcase) if @filters[:symbol].present?

      Result.new(
        notifications: scope.limit(50).to_a,
        filters: normalized_filters,
        counts: {
          total: SystemNotification.active.count,
          unread: SystemNotification.unread.count,
          high: SystemNotification.active.where(severity: "high").count
        }
      )
    end

    private

    def normalized_filters
      {
        kind: @filters[:kind].presence,
        severity: @filters[:severity].presence,
        status: @filters[:status].presence,
        symbol: @filters[:symbol].to_s.upcase.presence
      }
    end
  end
end
