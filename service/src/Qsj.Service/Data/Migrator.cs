using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;

namespace Qsj.Service.Data;

/// <summary>
/// `--migrate` (M25): brings the schema up to date, then makes the service's database user. Run as a
/// deploy step - a Container Apps Job on Azure, a one-shot container on Compose - under an identity
/// that may change the schema. The service itself runs under one that may only read and write rows
/// (decided at Start M25), so a compromised service cannot drop a table.
/// </summary>
public static class Migrator
{
    public static async Task<int> RunAsync(IServiceProvider services, CancellationToken ct)
    {
        using var scope = services.CreateScope();
        var log = scope.ServiceProvider.GetRequiredService<ILoggerFactory>().CreateLogger("Qsj.Migrate");
        var db = scope.ServiceProvider.GetRequiredService<QsjDb>();
        var sql = scope.ServiceProvider.GetRequiredService<IOptions<SqlOptions>>().Value;

        var pending = (await db.Database.GetPendingMigrationsAsync(ct)).ToList();
        log.LogInformation("Applying {Count} migration(s): {Names}", pending.Count, string.Join(", ", pending));
        await db.Database.MigrateAsync(ct);

        foreach (var statement in GrantStatements(sql))
        {
            await db.Database.ExecuteSqlRawAsync(statement, ct);
        }
        log.LogInformation("Schema at {Last}; service user {User} reads and writes", (await db.Database.GetAppliedMigrationsAsync(ct)).LastOrDefault(),
            sql.ServiceIdentityName != "" ? sql.ServiceIdentityName : sql.ServiceLogin != "" ? sql.ServiceLogin : "(none)");
        return 0;
    }

    /// <summary>
    /// The statements that make the service's user, idempotently. On Azure the user is the service's
    /// managed identity, made from its client id (WITH SID ... TYPE = E), which needs no Microsoft Graph
    /// lookup from the SQL server. On Compose it is a SQL login with a password from the environment.
    /// Names and secrets are checked or quoted here, since DDL takes no parameters.
    /// </summary>
    public static IReadOnlyList<string> GrantStatements(SqlOptions sql)
    {
        var list = new List<string>();
        string user;
        if (sql.ServiceIdentityName != "")
        {
            if (!Guid.TryParse(sql.ServiceIdentityClientId, out var clientId))
            {
                throw new InvalidOperationException("Sql:ServiceIdentityClientId must be the identity's client id");
            }
            user = Name(sql.ServiceIdentityName);
            // SQL Server's uniqueidentifier bytes are .NET's Guid.ToByteArray() order.
            var sid = "0x" + Convert.ToHexString(clientId.ToByteArray());
            list.Add($"IF DATABASE_PRINCIPAL_ID(N'{user}') IS NULL CREATE USER [{user}] WITH SID = {sid}, TYPE = E;");
        }
        else if (sql.ServiceLogin != "")
        {
            user = Name(sql.ServiceLogin);
            var password = sql.ServicePassword.Replace("'", "''");
            list.Add($"IF SUSER_ID(N'{user}') IS NULL CREATE LOGIN [{user}] WITH PASSWORD = N'{password}', CHECK_POLICY = OFF;");
            list.Add($"IF DATABASE_PRINCIPAL_ID(N'{user}') IS NULL CREATE USER [{user}] FOR LOGIN [{user}];");
        }
        else
        {
            return list;
        }
        list.Add($"ALTER ROLE db_datareader ADD MEMBER [{user}];");
        list.Add($"ALTER ROLE db_datawriter ADD MEMBER [{user}];");
        return list;
    }

    private static string Name(string name)
    {
        if (name.Length is 0 or > 128 || !name.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_'))
        {
            throw new InvalidOperationException($"Not a user name this will put into DDL: {name}");
        }
        return name;
    }

    /// <summary>
    /// Waits for the database to answer: a container still starting on Compose, or a paused Azure
    /// SQL free database resuming (about a minute).
    /// </summary>
    public static async Task WaitForAsync(QsjDb db, ILogger log, TimeSpan patience, CancellationToken ct)
    {
        var until = DateTimeOffset.UtcNow + patience;
        while (true)
        {
            try
            {
                await using var conn = new SqlConnection(db.Database.GetConnectionString());
                await conn.OpenAsync(ct);
                return;
            }
            // 4060: the server answers but the database is not there yet, which a migration makes.
            catch (SqlException e) when (e.Number == 4060)
            {
                return;
            }
            catch (SqlException e) when (DateTimeOffset.UtcNow < until)
            {
                log.LogInformation("Database not answering yet ({Number})", e.Number);
            }
            await Task.Delay(TimeSpan.FromSeconds(3), ct);
        }
    }
}
