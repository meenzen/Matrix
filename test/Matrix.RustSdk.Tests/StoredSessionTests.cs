using System.Text.Json;
using Matrix.RustSdk.Bindings;

namespace Matrix.RustSdk.Tests;

/// <summary>
/// The format of <c>session.json</c>: files written by older versions have to stay readable, whatever the SDK renames.
/// </summary>
public class StoredSessionTests
{
    [Test]
    [Arguments("None", SlidingSyncVersion.None)]
    [Arguments("Native", SlidingSyncVersion.Unstable)]
    [Arguments("Stable", SlidingSyncVersion.Stable)]
    public async Task SlidingSyncVersion_ShouldKeepItsNameInTheFile(string name, SlidingSyncVersion version)
    {
        // Arrange
        string json = $$"""
            {
              "version": 1,
              "state": "Active",
              "deviceId": "DEVICE",
              "session": {
                "accessToken": "token",
                "refreshToken": null,
                "userId": "@user:localhost",
                "deviceId": "DEVICE",
                "homeserverUrl": "http://localhost",
                "oauthData": null,
                "slidingSyncVersion": "{{name}}"
              }
            }
            """;

        // Act
        SessionFile file = JsonSerializer.Deserialize(json, SessionFileJsonContext.Default.SessionFile)!;
        Session session = file.Session!.ToSession();
        string written = JsonSerializer.Serialize(
            file with
            {
                Session = StoredSession.From(session),
            },
            SessionFileJsonContext.Default.SessionFile
        );

        // Assert
        await Assert.That(session.SlidingSyncVersion).IsEqualTo(version);
        await Assert.That(written).Contains($"\"slidingSyncVersion\": \"{name}\"");
    }
}
