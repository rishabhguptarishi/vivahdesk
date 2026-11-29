module Ask
  # 20 questions an hour per asker, counted in Rails.cache (not per IP). Keys are
  # "ask:user:<id>" or "ask:household:<id>". The increment is atomic in the cache
  # store, so concurrent requests cannot slip past the limit.
  class RateLimiter
    LIMIT = 20
    WINDOW = 1.hour

    def self.allow?(key)
      Rails.cache.write(key, 0, expires_in: WINDOW, unless_exist: true)
      count = Rails.cache.increment(key, 1, expires_in: WINDOW)
      !count.nil? && count <= LIMIT
    end
  end
end
