#include "Modules/ModuleManager.h"

class FGGLaunchModule : public IModuleInterface
{
public:
	virtual void StartupModule() override
	{
		FModuleManager::Get().LoadModuleChecked(TEXT("HTTP"));
		FModuleManager::Get().LoadModuleChecked(TEXT("WebSockets"));
	}
};

IMPLEMENT_MODULE(FGGLaunchModule, GGLaunch)
