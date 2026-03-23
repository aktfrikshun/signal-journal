module MarketData
  class QuoteFetcher
    BATCH_SIZE = 8

    def self.fetch(symbol, provider_override: nil)
      requested_symbol = symbol.to_s.upcase
      normalized = fetch_many([requested_symbol], provider_override: provider_override).fetch(requested_symbol)

      Rails.logger.info(
        "QuoteFetcher.fetch symbol=#{requested_symbol} provider=#{normalized[:provider]} returned_symbol=#{normalized[:symbol]} price=#{normalized[:price]} fallback_used=#{normalized[:fallback_used]} quote_quality=#{normalized[:quote_quality]}"
      )

      normalized
    end

    def self.fetch_many(symbols, provider_override: nil)
      requested_symbols = normalize_symbols(symbols)
      return {} if requested_symbols.empty?

      provider_name = configured_provider_name
      provider = provider_override || provider_for(provider_name)

      requested_symbols.each_slice(BATCH_SIZE).each_with_object({}) do |symbol_chunk, all_results|
        chunk_results = fetch_chunk(symbol_chunk, provider: provider, provider_name: provider_name)
        all_results.merge!(chunk_results)
      end
    end

    private

    def self.fetch_chunk(symbol_chunk, provider:, provider_name:)
      raw_results = if provider.respond_to?(:fetch_many)
        provider.fetch_many(symbol_chunk)
      else
        symbol_chunk.index_with { |symbol| provider.fetch(symbol) }
      end

      symbol_chunk.each_with_object({}) do |symbol, results|
        raw_quote = raw_results[symbol] || raw_results[symbol.to_sym]
        if raw_quote.blank?
          results[symbol] = fallback_quote_for(symbol, provider_name: provider_name, reason: "missing_batch_result")
          Rails.logger.error(
            "QuoteFetcher.fetch_many symbol=#{symbol} provider=#{provider_name} failed=missing_batch_result fallback_used=true quote_quality=#{results[symbol][:quote_quality]}"
          )
        else
          results[symbol] = normalize_quote(symbol, raw_quote, provider_name: provider_name)
        end
      end
    rescue StandardError => e
      Rails.logger.error(
        "QuoteFetcher.fetch_many provider=#{provider_name} symbols=#{symbol_chunk.join(',')} failed=#{e.message}"
      )
      symbol_chunk.index_with { |symbol| fallback_quote_for(symbol, provider_name: provider_name, reason: e.message) }
    end

    def self.provider_for(provider_name)
      case provider_name
      when "twelvedata"
        MarketData::Providers::TwelveDataProvider.new
      when "finnhub"
        MarketData::Providers::FinnhubProvider.new
      when "alpha_vantage"
        MarketData::Providers::AlphaVantageProvider.new
      else
        MarketData::Providers::StubProvider.new
      end
    end

    def self.configured_provider_name
      ENV["MARKET_DATA_PROVIDER"].to_s.presence_in(%w[twelvedata finnhub alpha_vantage stub]) || "stub"
    end

    def self.normalize_symbols(symbols)
      Array(symbols).map { |symbol| symbol.to_s.upcase.strip }.reject(&:blank?).uniq
    end

    def self.normalize_quote(requested_symbol, raw_quote, provider_name:)
      returned_symbol = raw_quote[:symbol].to_s.upcase.presence || requested_symbol
      symbol_mismatch = returned_symbol != requested_symbol
      quote_quality = raw_quote[:quote_quality].presence || "ok"
      quote_quality = "suspect" if symbol_mismatch

      {
        symbol: requested_symbol,
        price: raw_quote[:price]&.to_f,
        day_high: raw_quote[:day_high]&.to_f,
        day_low: raw_quote[:day_low]&.to_f,
        volume: raw_quote[:volume]&.to_i,
        as_of: raw_quote[:as_of] || Time.current,
        provider: raw_quote[:provider].presence || provider_name,
        fallback_used: raw_quote[:fallback_used] || false,
        quote_quality: quote_quality,
        returned_symbol: returned_symbol,
        error: raw_quote[:error],
        warnings: Array(raw_quote[:warnings]).tap do |warnings|
          warnings << "Provider returned symbol #{returned_symbol} for #{requested_symbol}" if symbol_mismatch
        end
      }
    end

    def self.fallback_quote_for(symbol, provider_name:, reason:)
      base_price = MarketData::Providers::StubProvider.base_price_for(symbol)

      {
        symbol: symbol,
        price: base_price,
        day_high: (base_price * 1.01).round(2),
        day_low: (base_price * 0.99).round(2),
        volume: MarketData::Providers::StubProvider.volume_for(symbol),
        as_of: Time.current,
        provider: provider_name,
        fallback_used: true,
        quote_quality: "fallback",
        returned_symbol: symbol,
        error: reason,
        warnings: ["Fallback quote generated because provider data was unavailable"]
      }
    end
  end
end
