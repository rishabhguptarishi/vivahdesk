module MoneyHelper
  # Rupees with Indian digit grouping: 150000 -> "₹1,50,000".
  def rupees(amount)
    digits = amount.to_i.abs.to_s
    head = digits.length > 3 ? digits[0...-3] : ""
    grouped = [ head.reverse.scan(/\d{1,2}/).join(",").reverse, digits.last(3) ].reject(&:empty?).join(",")
    "#{'-' if amount.to_i.negative?}₹#{grouped}"
  end
end
