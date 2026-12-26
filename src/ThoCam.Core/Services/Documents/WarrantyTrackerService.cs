using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Documents;

public enum WarrantyStatusKind
{
    Expired,
    ExpiringSoon,
    Active
}

public sealed record WarrantyAlertItem(
    WarrantyItem Item,
    WarrantyStatusKind Status,
    int DaysRemaining,
    bool MaintenanceDueSoon
);

public static class WarrantyTrackerService
{
    public static IReadOnlyList<WarrantyAlertItem> EvaluateAll(
        IEnumerable<ProjectDocument> projects,
        DateTime? referenceDate = null,
        int warningWindowDays = 30)
    {
        DateTime today = (referenceDate ?? DateTime.Today).Date;
        var results = new List<WarrantyAlertItem>();

        foreach (var proj in projects)
        {
            foreach (var w in proj.Warranties)
            {
                int days = (w.WarrantyEndsAt.Date - today).Days;
                var kind = days < 0
                    ? WarrantyStatusKind.Expired
                    : days <= warningWindowDays
                        ? WarrantyStatusKind.ExpiringSoon
                        : WarrantyStatusKind.Active;

                bool maintDue = w.NextMaintenanceAt.HasValue && (w.NextMaintenanceAt.Value.Date - today).Days <= warningWindowDays;
                results.Add(new WarrantyAlertItem(w, kind, days, maintDue));
            }
        }

        return results.OrderBy(r => r.DaysRemaining).ToList();
    }
}
