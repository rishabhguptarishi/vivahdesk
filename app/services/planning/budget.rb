module Planning
  # The budget page's arithmetic: planned, committed and paid per category,
  # optionally for one side only. Each source row is filtered by its own side
  # (a budget line's, a payment's, a booked vendor's for its unpaid remainder),
  # so the bride, groom and both figures always add up to the unfiltered ones.
  class Budget
    Row = Data.define(:category, :planned, :committed, :paid) do
      # Never over without a planned amount.
      def over?
        !planned.nil? && committed > planned
      end
    end

    def initialize(wedding, side: nil)
      @wedding = wedding
      @side = side&.to_s
      raise ArgumentError, "unknown side: #{side}" if @side && Wedding::SIDES.map(&:to_s).exclude?(@side)
    end

    # One row per category that has a line, a payment or a booked remainder, in
    # Planning::CATEGORIES order.
    def rows
      @rows ||= begin
        planned = sides(@wedding.budget_lines).group(:category).sum(:planned_rupees)
        spent = sides(@wedding.payments).group(:category).sum(:amount_rupees)
        paid = sides(@wedding.payments.paid).group(:category).sum(:amount_rupees)
        remainder = remainders
        CATEGORIES.filter_map do |category|
          next unless planned.key?(category) || spent.key?(category) || remainder.key?(category)

          Row.new(category:, planned: planned[category],
                  committed: spent.fetch(category, 0) + remainder.fetch(category, 0),
                  paid: paid.fetch(category, 0))
        end
      end
    end

    def totals
      planned = rows.filter_map(&:planned)
      Row.new(category: nil, planned: planned.empty? ? nil : planned.sum,
              committed: rows.sum(&:committed), paid: rows.sum(&:paid))
    end

    # Unpaid payments due within `within` days of `today`, overdue ones included.
    def due_soon(today:, within: 14)
      sides(@wedding.payments.unpaid).where(due_on: ..(today + within)).includes(:vendor).order(:due_on, :id)
    end

    private

    def sides(relation)
      @side ? relation.where(side: @side) : relation
    end

    # For each booked vendor, what its agreed amount exceeds all its payments
    # (on every side) by, summed per category on the vendor's own side.
    def remainders
      totals = Payment.where(wedding_id: @wedding.id).where.not(vendor_id: nil)
        .group(:vendor_id).select("vendor_id, SUM(amount_rupees) AS total")
      sides(@wedding.vendors.booked)
        .joins("LEFT JOIN (#{totals.to_sql}) vendor_payments ON vendor_payments.vendor_id = vendors.id")
        .where("vendors.agreed_rupees > COALESCE(vendor_payments.total, 0)")
        .group(:category)
        .sum("vendors.agreed_rupees - COALESCE(vendor_payments.total, 0)")
        .transform_values(&:to_i)
    end
  end
end
