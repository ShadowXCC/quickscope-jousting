using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace Qsj.Service.Data;

/// <summary>
/// For `dotnet ef migrations add` only: a context with no database behind it. Migrations are written
/// from the model and applied by `--migrate`, never by the tool against a live database.
/// </summary>
public sealed class DesignTimeDb : IDesignTimeDbContextFactory<QsjDb>
{
    public QsjDb CreateDbContext(string[] args) =>
        new(new DbContextOptionsBuilder<QsjDb>().UseSqlServer("Server=design-time;Database=qsj").Options);
}
