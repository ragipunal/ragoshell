#include "gtest/gtest.h"

#include <QByteArray>
#include <QTemporaryDir>

#include "ragoshell/core/utils/AppPaths.h"

// Isolate every local or CI rago_unit_tests invocation from the developer's
// real settings folder and OS credential store (Windows Credential Manager,
// macOS Keychain, Linux Secret Service). Tests that specifically exercise the
// platform store opt in locally via productEnvName("KEYSTORE") overrides.
int main(int argc, char **argv)
{
    ::testing::InitGoogleTest(&argc, argv);

    QTemporaryDir isolatedConfigDir;
    const QByteArray cfgVar = RagoShell::productEnvName("CONFIG_DIR").toLatin1();
    const QByteArray ksVar = RagoShell::productEnvName("KEYSTORE").toLatin1();

    if (!qEnvironmentVariableIsSet(cfgVar.constData()) && isolatedConfigDir.isValid())
        qputenv(cfgVar.constData(), isolatedConfigDir.path().toUtf8());
    if (!qEnvironmentVariableIsSet(ksVar.constData()))
        qputenv(ksVar.constData(), QByteArrayLiteral("file"));

    return RUN_ALL_TESTS();
}
