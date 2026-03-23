module MarketData
  module Providers
    class StubProvider
      def self.base_price_for(symbol)
        normalized = symbol.to_s.upcase
        known_prices = {
          "NVDA" => 875.50,
          "AAPL" => 178.25,
          "MRVL" => 71.80,
          "MSFT" => 412.75,
          "AMZN" => 158.90,
          "TSLA" => 198.50,
          "META" => 492.30,
          "AMD" => 172.45,
          "GOOGL" => 142.80,
          "NFLX" => 595.75
        }
        return known_prices[normalized] if known_prices.key?(normalized)

        hash = normalized.each_byte.sum
        price_band = 12 + (hash % 240)
        cents = ((hash * 17) % 100) / 100.0
        (price_band + cents).round(2)
      end

      def self.volume_for(symbol)
        hash = symbol.to_s.upcase.each_byte.reduce(0, :+)
        500_000 + ((hash * 13_579) % 12_000_000)
      end

      def fetch(symbol)
        normalized = symbol.to_s.upcase
        base_price = self.class.base_price_for(normalized)
        hash = normalized.each_byte.sum
        minute_bucket = Time.current.utc.strftime("%Y%m%d%H%M").to_i
        drift = (((hash + minute_bucket) % 17) - 8) / 100.0
        price = (base_price * (1 + drift / 8.0)).round(2)
        day_high = [price, (price * 1.012).round(2)].max
        day_low = [(price * 0.988).round(2), price].min

        {
          symbol: normalized,
          price: price,
          day_high: day_high,
          day_low: day_low,
          volume: self.class.volume_for(normalized),
          as_of: Time.current,
          provider: "stub",
          fallback_used: false,
          quote_quality: "ok",
          warnings: ["Stub provider quote"]
        }
      end
    end
  end
end
