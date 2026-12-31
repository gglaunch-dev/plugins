using UnrealBuildTool;

public class GGLaunch : ModuleRules
{
	public GGLaunch(ReadOnlyTargetRules Target) : base(Target)
	{
		PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;

		PublicDependencyModuleNames.AddRange(new string[] { "Core", "CoreUObject", "Engine" });
		PrivateDependencyModuleNames.AddRange(new string[] { "HTTP", "WebSockets", "Json", "JsonUtilities" });
	}
}
