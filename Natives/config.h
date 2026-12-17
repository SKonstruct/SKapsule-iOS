#ifndef CONFIG_H
#define CONFIG_H

#define CONFIG_VERSION "2.0.0"
#define CONFIG_BRANCH "main"
#define CONFIG_COMMIT "3df491f"

/* #undef CONFIG_RELEASE */
#ifdef CONFIG_RELEASE
#define CONFIG_TYPE "release"
#else
#define CONFIG_TYPE "debug"
#endif

#endif /* CONFIG_H */
