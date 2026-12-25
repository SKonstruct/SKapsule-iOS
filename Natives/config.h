#ifndef CONFIG_H
#define CONFIG_H

#define CONFIG_VERSION "2.1.3"
#define CONFIG_BRANCH "main"
#define CONFIG_COMMIT "f8b1e48"

/* #undef CONFIG_RELEASE */
#ifdef CONFIG_RELEASE
#define CONFIG_TYPE "release"
#else
#define CONFIG_TYPE "debug"
#endif

#endif /* CONFIG_H */
