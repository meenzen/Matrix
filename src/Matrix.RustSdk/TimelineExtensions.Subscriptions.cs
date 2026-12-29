using Matrix.RustSdk.Bindings.Sdk;
using Matrix.RustSdk.Subscriptions;

namespace Matrix.RustSdk.Bindings;

/// <summary>
/// Helpers for <see cref="Timeline"/>.
/// </summary>
public static partial class TimelineExtensions
{
    /// <summary>
    /// Watches the items of the timeline. Yields the changes in batches, starting with a
    /// <see cref="VectorDiff{T}.Reset"/> containing the current items. Applying them to a list in order keeps a copy of
    /// the timeline.
    /// </summary>
    /// <param name="timeline">The timeline.</param>
    /// <include file="Subscriptions/Subscriptions.xml" path="docs/cancellationToken/*"/>
    /// <remarks>
    /// <include file="Subscriptions/Subscriptions.xml" path="docs/stream/*"/>
    /// <include file="Subscriptions/Subscriptions.xml" path="docs/diffs/*"/>
    /// <include file="Subscriptions/Subscriptions.xml" path="docs/disposable/*"/>
    /// <para>Disposing a diff disposes the items it contains, don't dispose diffs whose items you keep.</para>
    /// </remarks>
    [Subscription(nameof(Timeline.AddListener), SubscriptionBuffer.All)]
    public static partial IAsyncEnumerable<VectorDiff<TimelineItem>[]> WatchItemDiffsAsync(
        this Timeline timeline,
        CancellationToken cancellationToken = default
    );

    /// <summary>
    /// Watches the back pagination of the live timeline. Yields its status, starting with the current one.
    /// </summary>
    /// <param name="timeline">The timeline.</param>
    /// <include file="Subscriptions/Subscriptions.xml" path="docs/cancellationToken/*"/>
    /// <remarks><include file="Subscriptions/Subscriptions.xml" path="docs/state/*"/></remarks>
    /// <exception cref="ClientException">
    /// The timeline isn't a live timeline, thrown when the enumeration starts.
    /// </exception>
    [Subscription(nameof(Timeline.SubscribeToBackPaginationStatus), SubscriptionBuffer.Latest)]
    public static partial IAsyncEnumerable<PaginationStatus> WatchBackPaginationStatusAsync(
        this Timeline timeline,
        CancellationToken cancellationToken = default
    );

    /// <summary>
    /// Watches up to where the user has read the timeline. Yields the id of the closest visible event at or before the
    /// fully read marker, starting with the current one, then each time it changes.
    /// </summary>
    /// <param name="timeline">The timeline.</param>
    /// <include file="Subscriptions/Subscriptions.xml" path="docs/cancellationToken/*"/>
    /// <remarks>
    /// <include file="Subscriptions/Subscriptions.xml" path="docs/state/*"/>
    /// <para>
    /// If no such event is loaded it is the id of the event the marker points to, which may not be in the timeline. Without
    /// a marker the latest read receipt of the user is used, the value is <see langword="null"/> if there is neither or
    /// the timeline doesn't track it.
    /// </para>
    /// </remarks>
    /// <seealso cref="Timeline.FullyReadEventId"/>
    [Subscription(nameof(Timeline.SubscribeToFullyReadEventId), SubscriptionBuffer.Latest)]
    public static partial IAsyncEnumerable<string?> WatchFullyReadEventIdAsync(
        this Timeline timeline,
        CancellationToken cancellationToken = default
    );
}
