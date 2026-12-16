using Matrix.RustSdk.Bindings;
using Terminal.Gui.App;

namespace Matrix.RustSdk.Examples.TuiClient;

public static class TuiClient
{
    /// <summary>
    /// Runs the client on the initialized <paramref name="app"/> until the user quits or
    /// <paramref name="cancellationToken"/> is cancelled: the chat window with the stored session, the login window
    /// first if there is none. Logging out goes back to the login window. <paramref name="settings"/> decide how the
    /// client interacts with the desktop (notifications, opening attachments).
    /// </summary>
    /// <remarks>
    /// Call it on the thread that initialized <paramref name="app"/>, it runs the main loop on the calling thread:
    /// Terminal.Gui only runs continuations posted to its <see cref="SynchronizationContext"/> on that thread. It
    /// blocks while it restores, logs out or disposes the session between two windows, the main loop doesn't run
    /// then.
    /// </remarks>
    public static void Run(
        IApplication app,
        LoginOptions options,
        ClientSettings? settings = null,
        CancellationToken cancellationToken = default
    )
    {
        while (!cancellationToken.IsCancellationRequested)
        {
            MatrixSession? session = null;
            string? error = null;
            try
            {
                session = Wait(() => MatrixSession.TryRestoreAsync(options.DataDirectory));
            }
            // another instance uses the data directory (DataDirectoryLockedException), a session.json or store that
            // can't be used, a wrong store passphrase
            catch (Exception e)
                when (e
                        is IOException
                            or UnauthorizedAccessException
                            or InvalidOperationException
                            or ClientBuildException
                            or ClientException
                )
            {
                error = $"Restoring the session failed: {e.Message}";
            }
            session ??= Login(app, options, error, cancellationToken);
            if (session is null)
            {
                return;
            }

            bool logout;
            ChatWindow chatWindow = new(app, session, settings);
            try
            {
                Run(app, chatWindow, cancellationToken);
                logout = chatWindow.IsLogoutRequested;
            }
            finally
            {
                Wait(chatWindow.DisposeAsync);
            }
            if (!logout)
            {
                Wait(session.DisposeAsync);
                return;
            }

            try
            {
                Wait(session.LogoutAsync);
            }
            catch (ClientException)
            {
                // the homeserver can't be reached, the session is still stored and restored again
                continue;
            }
            // the password was used, the login form asks for it again
            options = options with { Password = null };
        }
    }

    private static MatrixSession? Login(
        IApplication app,
        LoginOptions options,
        string? error,
        CancellationToken cancellationToken
    )
    {
        using LoginWindow loginWindow = new(options, error);
        Run(app, loginWindow, cancellationToken);
        return loginWindow.Session;
    }

    /// <summary>
    /// Runs the main loop on the calling thread until <paramref name="window"/> is closed or
    /// <paramref name="cancellationToken"/> is cancelled.
    /// </summary>
    private static void Run(IApplication app, IRunnable window, CancellationToken cancellationToken)
    {
        using CancellationTokenRegistration registration = cancellationToken.Register(() =>
            app.Invoke(() => app.RequestStop(window))
        );
        app.Run(window);
    }

    /// <summary>
    /// Runs <paramref name="work"/> on the thread pool and blocks until it finished. An await would continue on a
    /// thread pool thread, the next window would then run the main loop on a thread Terminal.Gui doesn't drain posted
    /// continuations on.
    /// </summary>
    private static T Wait<T>(Func<Task<T>> work) =>
#pragma warning disable VSTHRD002 // no main loop runs between two windows, nothing waits for this thread
        Task.Run(work).GetAwaiter().GetResult();
#pragma warning restore VSTHRD002

    private static void Wait(Func<Task> work) =>
#pragma warning disable VSTHRD002 // see above
        Task.Run(work).GetAwaiter().GetResult();
#pragma warning restore VSTHRD002

    private static void Wait(Func<ValueTask> work) => Wait(() => work().AsTask());
}
