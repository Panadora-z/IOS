using System.Globalization;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Documents;

public sealed record QuoteTotals(
    decimal Subtotal,
    decimal DiscountTotal,
    decimal TaxableBase,
    decimal VatAmount,
    decimal GrandTotal,
    decimal DepositAmount,
    decimal BalanceDue,
    int ActiveLineCount
);

public static class QuoteService
{
    public static QuoteTotals ComputeTotals(QuoteSection quote)
    {
        var active = quote.Lines.Where(l => !l.IsDeleted).ToList();
        decimal subtotal = active.Sum(l => l.LineTotal);

        decimal discount = 0m;
        if (!quote.DiscountCleared)
        {
            if (quote.DiscountAmount > 0) discount = quote.DiscountAmount;
            else if (quote.DiscountPercent > 0) discount = Math.Round(subtotal * quote.DiscountPercent / 100m, 0, MidpointRounding.AwayFromZero);
        }
        discount = Math.Clamp(discount, 0m, subtotal);

        decimal taxable = Math.Max(0m, subtotal - discount);
        decimal vat = quote.VatEnabled && !quote.VatCleared && quote.VatPercent > 0
            ? Math.Round(taxable * quote.VatPercent / 100m, 0, MidpointRounding.AwayFromZero)
            : 0m;

        decimal grandTotal = taxable + vat;
        decimal deposit = !quote.DepositCleared ? Math.Clamp(quote.DepositAmount, 0m, grandTotal) : 0m;
        decimal balance = Math.Max(0m, grandTotal - deposit);

        return new QuoteTotals(subtotal, discount, taxable, vat, grandTotal, deposit, balance, active.Count);
    }

    /// <summary>
    /// Parses Vietnamese/English currency inputs safely (e.g., "150.000", "150,000", "150000" -> 150000; deleting one zero from "150.000" -> "150.00" -> 15000, not 150).
    /// </summary>
    public static decimal ParseMoneyVnd(string raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return 0m;
        string digitsOnly = new(raw.Where(char.IsDigit).ToArray());
        if (string.IsNullOrEmpty(digitsOnly)) return 0m;
        return decimal.TryParse(digitsOnly, NumberStyles.Integer, CultureInfo.InvariantCulture, out var val) ? val : 0m;
    }

    public static void SoftDeleteLine(QuoteSection quote, string lineId)
    {
        var line = quote.Lines.FirstOrDefault(l => l.Id == lineId);
        if (line is not null)
        {
            line.IsDeleted = true;
            line.UpdatedAt = DateTime.UtcNow;
            quote.UpdatedAt = DateTime.UtcNow;
        }
    }

    public static void ApplyCombo(QuoteSection quote, MaterialCombo combo)
    {
        foreach (var item in combo.Items.Where(i => !i.IsDeleted))
        {
            quote.Lines.Add(new QuoteLineItem
            {
                Name = item.Name,
                Unit = item.Unit,
                Quantity = item.Quantity,
                UnitPrice = item.UnitPrice,
                WarrantyMonths = item.WarrantyMonths,
                Note = item.Note
            });
        }
        quote.UpdatedAt = DateTime.UtcNow;
    }
}
