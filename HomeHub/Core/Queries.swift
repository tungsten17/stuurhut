import Foundation

/// Alle opdrachten aan de Unraid-API. `tools/check-queries.mjs` controleert ze tegen het officiële schema.
enum Q {
    static let system = "query System { info { os { distro release kernel hostname uptime } cpu { brand cores threads } versions { core { unraid api } } } }"
    static let metrics = "query Metrics { metrics { cpu { percentTotal cpus { percentTotal } } memory { total used available percentTotal } network { name operstate rxSec txSec } } }"
    static let temperature = "query Temperature { metrics { temperature { sensors { id name type current { value unit status } } } } }"

    static let containers = "query Containers { docker { containers { id names image state status autoStart autoStartOrder autoStartWait labels hostConfig { networkMode } ports { ip privatePort publicPort type } } } }"
    static let containerExtras = "query ContainerExtras { docker { containers { id iconUrl webUiUrl shell } } }"
    static let containerUpdates = "query ContainerUpdates { docker { containerUpdateStatuses { name updateStatus } } }"
    static let containerLogs = "query ContainerLogs($id: PrefixedID!, $tail: Int) { docker { logs(id: $id, tail: $tail) { lines { timestamp message } } } }"
    static let containerDetails = "query ContainerDetails($id: PrefixedID!) { docker { container(id: $id) { id command created mounts } } }"

    static let startContainer = "mutation StartContainer($id: PrefixedID!) { docker { start(id: $id) { id } } }"
    static let stopContainer = "mutation StopContainer($id: PrefixedID!) { docker { stop(id: $id) { id } } }"
    static let restartContainer = "mutation RestartContainer($id: PrefixedID!) { docker { restart(id: $id) { id } } }"
    static let pauseContainer = "mutation PauseContainer($id: PrefixedID!) { docker { pause(id: $id) { id } } }"
    static let unpauseContainer = "mutation UnpauseContainer($id: PrefixedID!) { docker { unpause(id: $id) { id } } }"
    static let updateContainer = "mutation UpdateContainer($id: PrefixedID!) { docker { updateContainer(id: $id) { id } } }"
    static let updateContainers = "mutation UpdateContainers($ids: [PrefixedID!]!) { docker { updateContainers(ids: $ids) { id } } }"
    static let removeContainer = "mutation RemoveContainer($id: PrefixedID!, $withImage: Boolean) { docker { removeContainer(id: $id, withImage: $withImage) } }"
    static let autostart = "mutation Autostart($entries: [DockerAutostartEntryInput!]!) { docker { updateAutostartConfiguration(entries: $entries) } }"
    static let refreshDigests = "mutation RefreshDigests { refreshDockerDigests }"

    static let plugins = "query InstalledPlugins { installedUnraidPlugins }"

    static let vms = "query VMs { vms { domains { id name state } } }"
    static let startVM = "mutation StartVM($id: PrefixedID!) { vm { start(id: $id) } }"
    static let stopVM = "mutation StopVM($id: PrefixedID!) { vm { stop(id: $id) } }"
    static let pauseVM = "mutation PauseVM($id: PrefixedID!) { vm { pause(id: $id) } }"
    static let resumeVM = "mutation ResumeVM($id: PrefixedID!) { vm { resume(id: $id) } }"
    static let rebootVM = "mutation RebootVM($id: PrefixedID!) { vm { reboot(id: $id) } }"
    static let forceStopVM = "mutation ForceStopVM($id: PrefixedID!) { vm { forceStop(id: $id) } }"
    static let resetVM = "mutation ResetVM($id: PrefixedID!) { vm { reset(id: $id) } }"

    static let array = "query ArrayStatus { array { state capacity { kilobytes { free used total } } parityCheckStatus { status progress speed errors running paused } boot { id name device size status temp numErrors fsSize fsFree fsUsed } parities { id name device size status temp numErrors fsSize fsFree fsUsed } disks { id name device size status temp numErrors fsSize fsFree fsUsed } caches { id name device size status temp numErrors fsSize fsFree fsUsed } } }"
    static let shares = "query Shares { shares { id name comment free used } }"
    static let startArray = "mutation StartArray { array { setState(input: { desiredState: START }) { state } } }"
    static let stopArray = "mutation StopArray { array { setState(input: { desiredState: STOP }) { state } } }"
    static let startParity = "mutation StartParity($correct: Boolean!) { parityCheck { start(correct: $correct) } }"
    static let pauseParity = "mutation PauseParity { parityCheck { pause } }"
    static let resumeParity = "mutation ResumeParity { parityCheck { resume } }"
    static let cancelParity = "mutation CancelParity { parityCheck { cancel } }"

    static let notificationCount = "query NotificationCount { notifications { overview { unread { info warning alert total } } } }"
    static let notifications = "query Notifications($filter: NotificationFilter!) { notifications { list(filter: $filter) { id title subject description importance timestamp formattedTimestamp } } }"
    static let archiveNotification = "mutation ArchiveNotification($id: PrefixedID!) { archiveNotification(id: $id) { id } }"
    static let archiveAll = "mutation ArchiveAll { archiveAll { unread { total } } }"
    static let deleteNotification = "mutation DeleteNotification($id: PrefixedID!, $type: NotificationType!) { deleteNotification(id: $id, type: $type) { unread { total } } }"

    static let logFiles = "query LogFiles { logFiles { name path size modifiedAt } }"
    static let logFile = "query LogFile($path: String!, $lines: Int) { logFile(path: $path, lines: $lines) { content totalLines } }"

    static let containerStats = "subscription ContainerStats { dockerContainerStats { id cpuPercent memUsage memPercent netIO blockIO } }"
}
