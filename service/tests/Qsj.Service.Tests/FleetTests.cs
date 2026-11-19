using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Time.Testing;
using Qsj.Service.Data;
using Qsj.Service.Servers;

namespace Qsj.Service.Tests;

/// <summary>The janitor and the SQL the migrator writes. The fleet with a database is in the integration tests.</summary>
public sealed class FleetTests
{
    private static ServerSpec Spec(string name, DateTimeOffset expires) => new(name.Replace("qsj-", ""), name, "{}", "k", "r", expires);

    [Fact]
    public async Task The_janitor_removes_the_finished_and_the_expired_and_keeps_the_rest()
    {
        var clock = new FakeTimeProvider(DateTimeOffset.FromUnixTimeSeconds(1_800_000_000));
        var servers = new FakeProvisioner();
        var now = clock.GetUtcNow();
        await servers.CreateAsync(Spec("qsj-m-running0000", now.AddHours(1)), TestContext.Current.CancellationToken);
        await servers.CreateAsync(Spec("qsj-m-finished000", now.AddHours(1)), TestContext.Current.CancellationToken);
        await servers.CreateAsync(Spec("qsj-m-expired0000", now.AddSeconds(-400)), TestContext.Current.CancellationToken);
        await servers.CreateAsync(Spec("qsj-m-justexpired", now.AddSeconds(-100)), TestContext.Current.CancellationToken);
        servers.Terminate("qsj-m-finished000");

        var removed = await Janitor.SweepAsync(servers, clock, graceSec: 300, NullLogger.Instance, TestContext.Current.CancellationToken);

        Assert.Equal(["qsj-m-expired0000", "qsj-m-finished000"], removed.Order());
        Assert.Equal(["qsj-m-justexpired", "qsj-m-running0000"], servers.Servers.Keys.Order());
    }

    [Fact]
    public void An_identitys_sid_is_its_client_id_in_sql_servers_byte_order()
    {
        // The example in SQL Server's docs: CAST(CAST('6F9619FF-8B86-D011-B42D-00C04FC964FF' AS uniqueidentifier) AS varbinary(16)).
        var sql = Migrator.GrantStatements(new SqlOptions { ServiceIdentityName = "id-qsj-prod-service", ServiceIdentityClientId = "6F9619FF-8B86-D011-B42D-00C04FC964FF" });
        Assert.Contains("WITH SID = 0xFF19966F868B11D0B42D00C04FC964FF, TYPE = E", sql[0]);
        Assert.Contains("ALTER ROLE db_datareader ADD MEMBER [id-qsj-prod-service];", sql);
        Assert.Contains("ALTER ROLE db_datawriter ADD MEMBER [id-qsj-prod-service];", sql);
        // Read and write: nothing that alters the schema.
        Assert.DoesNotContain(sql, s => s.Contains("db_owner") || s.Contains("db_ddladmin"));
    }

    [Theory]
    [InlineData("qsj]; DROP TABLE Players;--")]
    [InlineData("a b")]
    [InlineData("")]
    public void A_name_that_could_break_out_of_ddl_is_refused(string name)
    {
        if (name == "")
        {
            Assert.Empty(Migrator.GrantStatements(new SqlOptions { ServiceLogin = name }));
            return;
        }
        Assert.Throws<InvalidOperationException>(() => Migrator.GrantStatements(new SqlOptions { ServiceLogin = name, ServicePassword = "x" }));
    }

    [Fact]
    public void A_local_password_is_quoted()
    {
        var sql = Migrator.GrantStatements(new SqlOptions { ServiceLogin = "qsj_service", ServicePassword = "it's" });
        Assert.Contains("PASSWORD = N'it''s'", sql[0]);
    }
}
