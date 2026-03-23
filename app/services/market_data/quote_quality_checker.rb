module MarketData
  class QuoteQualityChecker
    REPEATED_PRICE_THRESHOLD = 5
    FALLBACK_WARNING_RATIO = 0.5

    def self.check(recommendations:, quote_results:)
      new(recommendations: recommendations, quote_results: quote_results).check
    end

    def initialize(recommendations:, quote_results:)
      @recommendations = Array(recommendations)
      @quote_results = Array(quote_results)
      @quote_by_symbol = @quote_results.index_by { |quote| quote[:symbol].to_s.upcase }
    end

    def check
      repeated_price_groups = detect_repeated_prices
      per_symbol = build_per_symbol_flags(repeated_price_groups)
      fallback_count = @quote_results.count { |quote| quote[:fallback_used] || quote[:provider].to_s == "stub" }
      real_quote_count = @quote_results.count { |quote| quote[:price].present? && !quote[:fallback_used] && quote[:provider].to_s != "stub" }
      provider_counts = @quote_results.group_by { |quote| quote[:provider].presence || "unknown" }.transform_values(&:count)
      warnings = []

      if repeated_price_groups.any?
        warnings << "Repeated identical prices detected for #{repeated_price_groups.map { |price, symbols| "$#{price} across #{symbols.size} symbols" }.join(', ')}."
      end

      if @quote_results.any? && fallback_ratio(fallback_count) > FALLBACK_WARNING_RATIO
        warnings << "Quote refresh relied heavily on fallback or stub data (#{fallback_count}/#{@quote_results.size} symbols)."
      end

      suspicious_symbols = per_symbol.select { |_symbol, data| data[:status] == "suspect" }.keys.sort
      warning_symbols = per_symbol.select { |_symbol, data| data[:status] == "warning" }.keys.sort
      status = if suspicious_symbols.any?
        "suspect"
      elsif warnings.any? || warning_symbols.any?
        "warning"
      else
        "ok"
      end

      {
        status: status,
        warnings: warnings,
        repeated_price_groups: repeated_price_groups,
        fallback_count: fallback_count,
        real_quote_count: real_quote_count,
        provider_counts: provider_counts,
        suspicious_symbols: suspicious_symbols,
        warning_symbols: warning_symbols,
        per_symbol: per_symbol
      }
    end

    private

    def detect_repeated_prices
      grouped = @quote_results
        .select { |quote| quote[:price].present? }
        .group_by { |quote| format("%.2f", quote[:price].to_f) }

      grouped.each_with_object({}) do |(price, quotes), memo|
        symbols = quotes.map { |quote| quote[:symbol].to_s.upcase }.uniq
        memo[price] = symbols if symbols.size >= REPEATED_PRICE_THRESHOLD
      end
    end

    def build_per_symbol_flags(repeated_price_groups)
      repeated_symbols = repeated_price_groups.values.flatten.uniq

      @recommendations.each_with_object({}) do |recommendation, memo|
        symbol = recommendation.symbol.to_s.upcase
        quote = @quote_by_symbol[symbol] || {}
        warnings = []
        status = quote[:quote_quality].presence || "ok"

        if repeated_symbols.include?(symbol)
          warnings << "Received a repeated identical price shared by many symbols"
          status = "suspect"
        end

        if quote[:fallback_used]
          warnings << "Quote used fallback data"
          status = elevate_status(status, "warning")
        elsif quote[:provider].to_s == "stub"
          warnings << "Quote came from the stub provider"
          status = elevate_status(status, "warning")
        end

        sanity_warning = sanity_warning_for(recommendation, quote)
        if sanity_warning.present?
          warnings << sanity_warning
          status = "suspect"
        end

        memo[symbol] = {
          status: status,
          warnings: warnings,
          provider: quote[:provider],
          fallback_used: quote[:fallback_used] || false,
          quote_quality: status,
          price: quote[:price]
        }
      end
    end

    def sanity_warning_for(recommendation, quote)
      current_price = quote[:price].presence || recommendation.last_price
      return if current_price.blank?

      current_price = current_price.to_d
      if recommendation.target_price.present? && current_price > recommendation.target_price.to_d * 1.5
        return "Current price is far above the signal target and may be unreliable"
      end

      if recommendation.stop_loss_price.present? && current_price < recommendation.stop_loss_price.to_d * 0.5
        return "Current price is far below the stop and may be unreliable"
      end

      if recommendation.chartinglens_entry_price.present? && recommendation.chartinglens_entry_price.to_d < 20 && current_price > 100
        return "Current price looks inconsistent with a low-priced setup"
      end
    end

    def fallback_ratio(fallback_count)
      fallback_count.to_f / @quote_results.size
    end

    def elevate_status(current_status, next_status)
      priorities = { "ok" => 0, "fallback" => 1, "warning" => 1, "suspect" => 2 }
      priorities[next_status] > priorities[current_status] ? next_status : current_status
    end
  end
end
