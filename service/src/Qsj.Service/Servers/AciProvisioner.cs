using Azure;
using Azure.Core;
using Azure.Identity;
using Azure.ResourceManager;
using Azure.ResourceManager.ContainerInstance;
using Azure.ResourceManager.ContainerInstance.Models;
using Azure.ResourceManager.Models;
using Azure.ResourceManager.Resources;
using Microsoft.Extensions.Options;

namespace Qsj.Service.Servers;

/// <summary>
/// Game servers on Azure Container Instances (M25): one container group per match, with a public IP
/// and the game's UDP port, created through Azure Resource Manager with the service's managed
/// identity. That identity is a Contributor on the servers resource group and nowhere else, so this
/// class cannot touch anything but game servers.
///
/// The image is pulled from the registry by a second identity that holds AcrPull and nothing else,
/// attached to each group. The keys go in as secure environment variables: ARM never returns them,
/// and they never appear in the portal or in a log.
/// </summary>
public sealed class AciProvisioner : IServerProvisioner
{
    private readonly ServerOptions _o;
    private readonly ArmClient _arm;
    private readonly ILogger<AciProvisioner> _log;

    public AciProvisioner(IOptions<ServerOptions> options, ILogger<AciProvisioner> log)
    {
        _o = options.Value;
        _log = log;
        var credential = new DefaultAzureCredential(new DefaultAzureCredentialOptions
        {
            ManagedIdentityClientId = _o.Aci.ClientId == "" ? null : _o.Aci.ClientId,
        });
        _arm = new ArmClient(credential, _o.Aci.SubscriptionId);
    }

    public string Kind => "aci";

    private ResourceGroupResource Group =>
        _arm.GetResourceGroupResource(ResourceGroupResource.CreateResourceIdentifier(_o.Aci.SubscriptionId, _o.Aci.ResourceGroup));

    public async Task CreateAsync(ServerSpec spec, CancellationToken ct)
    {
        var container = new ContainerInstanceContainer("server", _o.Image,
            new ContainerResourceRequirements(new ContainerResourceRequestsContent(_o.MemoryGb, _o.Cpu)));
        container.Ports.Add(new ContainerPort(_o.Port) { Protocol = ContainerNetworkProtocol.Udp });
        container.EnvironmentVariables.Add(new ContainerEnvironmentVariable("QSJ_ORDERS") { Value = spec.OrdersJson });
        container.EnvironmentVariables.Add(new ContainerEnvironmentVariable("QSJ_TICKET_KEY") { SecureValue = spec.TicketKey });
        container.EnvironmentVariables.Add(new ContainerEnvironmentVariable("QSJ_REPORT_KEY") { SecureValue = spec.ReportKey });

        var data = new ContainerGroupData(new AzureLocation(_o.Aci.Location), [container], ContainerInstanceOperatingSystemType.Linux)
        {
            // A match is one run: a server that quits is finished, never restarted.
            RestartPolicy = ContainerGroupRestartPolicy.Never,
            IPAddress = new ContainerGroupIPAddress([new ContainerGroupPort(_o.Port) { Protocol = ContainerGroupNetworkProtocol.Udp }],
                ContainerGroupIPAddressType.Public),
            Identity = new ManagedServiceIdentity(ManagedServiceIdentityType.UserAssigned),
        };
        var pull = new ResourceIdentifier(_o.Aci.PullIdentityId);
        data.Identity.UserAssignedIdentities[pull] = new UserAssignedIdentity();
        data.ImageRegistryCredentials.Add(new ContainerGroupImageRegistryCredential(_o.Aci.RegistryServer) { Identity = pull });
        data.Tags[ServerTags.Match] = spec.MatchId;
        data.Tags[ServerTags.Expires] = spec.ExpiresAt.ToUnixTimeSeconds().ToString();
        data.Tags[ServerTags.App] = "qsj-server";

        // Started, not completed: the group comes up in its own time (most of it is the image pull),
        // and the server says when it listens. The caller is not held for it.
        await Group.GetContainerGroups().CreateOrUpdateAsync(WaitUntil.Started, spec.Name, data, ct);
        _log.LogInformation("Creating container group {Name} for {Match}", spec.Name, spec.MatchId);
    }

    public async Task<ServerInfo?> GetAsync(string name, CancellationToken ct)
    {
        try
        {
            var group = await Group.GetContainerGroupAsync(name, ct);
            return Read(group.Value.Data);
        }
        catch (RequestFailedException e) when (e.Status == 404)
        {
            return null;
        }
    }

    public async Task<IReadOnlyList<ServerInfo>> ListAsync(CancellationToken ct)
    {
        var all = new List<ServerInfo>();
        await foreach (var g in Group.GetContainerGroups().GetAllAsync(ct))
        {
            if (g.Data.Tags.ContainsKey(ServerTags.Match))
            {
                all.Add(Read(g.Data));
            }
        }
        return all;
    }

    public async Task DeleteAsync(string name, CancellationToken ct)
    {
        try
        {
            var group = await Group.GetContainerGroupAsync(name, ct);
            await group.Value.DeleteAsync(WaitUntil.Started, ct);
            _log.LogInformation("Deleting container group {Name}", name);
        }
        catch (RequestFailedException e) when (e.Status == 404)
        {
        }
    }

    private ServerInfo Read(ContainerGroupData d)
    {
        d.Tags.TryGetValue(ServerTags.Match, out var match);
        DateTimeOffset? expires = d.Tags.TryGetValue(ServerTags.Expires, out var e) && long.TryParse(e, out var unix)
            ? DateTimeOffset.FromUnixTimeSeconds(unix) : null;
        var ip = d.IPAddress?.IP?.ToString();
        var address = string.IsNullOrEmpty(ip) ? null : $"{ip}:{_o.Port}";
        return new ServerInfo(d.Name, match ?? "", StateOf(d), address, expires, null);
    }

    /// <summary>
    /// A group's provisioning state says whether Azure built it; its container's state says whether the
    /// server is still running. A list call carries no instance view, so a listed group reads as running
    /// until it is asked for by name.
    /// </summary>
    private static string StateOf(ContainerGroupData d)
    {
        var provisioning = d.ProvisioningState ?? "";
        if (provisioning is "Failed" or "Canceled")
        {
            return "failed";
        }
        var current = d.Containers.FirstOrDefault()?.InstanceView?.CurrentState?.State;
        if (current == "Terminated" || d.InstanceView?.State is "Stopped" or "Succeeded" or "Failed")
        {
            return "terminated";
        }
        if (current == "Running")
        {
            return "running";
        }
        return provisioning is "Succeeded" ? "running" : "creating";
    }
}
